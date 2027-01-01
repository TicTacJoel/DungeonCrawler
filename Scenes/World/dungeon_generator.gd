extends Node2D
class_name DungeonGenerator

## Builds a procedural floor on a 16px tile grid:
##  1. A random walk (with backtracking) over a grid of slots: entrance,
##     `general_room_count` general rooms, boss room, exit.
##  2. Every room rolls its own size; each grid column / row is as wide /
##     tall as its biggest room, so rooms pack tightly and corridors stay
##     short. Rooms sit at a random offset inside their slot.
##  3. 3-wide corridors connect neighbors (straight when the rooms line up,
##     otherwise with a jog in the gap between them).
##  4. DungeonTiles paints ground (biome of the floor) and walls; torches,
##     god rays, dust, fog and darkness are added on top.
##  5. Enemies spread over the general rooms; the boss waits in a big arena
##     (BossArena) with a safe zone at its entrance.
##
## All peers must end up with the IDENTICAL layout (rooms/enemies are not
## replicated, see enemy.gd): the server RPCs a seed and every peer runs the
## same deterministic generation from it. Only `rng` may be used here.

@warning_ignore_start("integer_division") # tile math on purpose

signal generation_complete
signal exit_reached

const TILE := DungeonTiles.TILE
const CORRIDOR_HALF_WIDTH := 1 # corridors are 3 tiles wide
## Free tiles between slots; vertical gap leaves room for 3-tile north walls.
const SLOT_GAP := Vector2i(6, 8)
const SIDES := {
	Vector2i.UP: "north",
	Vector2i.DOWN: "south",
	Vector2i.LEFT: "west",
	Vector2i.RIGHT: "east",
}

@export var general_room_count: int = 4
@export var general_room_min: Vector2i = Vector2i(12, 9)
@export var general_room_max: Vector2i = Vector2i(26, 17)
@export var entrance_room_size: Vector2i = Vector2i(13, 10)
@export var exit_room_size: Vector2i = Vector2i(12, 10)
@export var boss_room_size: Vector2i = Vector2i(34, 24)
## Depth (tiles) of the safe zone inside the boss room's entrance.
@export var safe_zone_depth: int = 6
## Rooms at least this wide and 11 tall can get pillars.
@export var pillar_min_room_width: int = 16

@export var enemy_scenes: Array[PackedScene] = []
@export var boss_scene: PackedScene
## One is picked per floor, cycling with depth.
@export var boss_definitions: Array[BossDefinition] = []
@export var dungeon_level: int = 1
@export var enemies_per_room: int = 3
## One extra enemy per room every this many floors (0 = never)...
@export var extra_enemy_every_floors: int = 2
## ...up to this many extra.
@export var max_extra_enemies: int = 3

var rooms: Dictionary = {} # Vector2i grid coord -> Room
var rng := RandomNumberGenerator.new()
var biome: DungeonTiles.Biome = DungeonTiles.Biome.GRASS

var floor_cells: Dictionary = {} # Vector2i -> true
var _pillar_cells: Dictionary = {}
var _ground: TileMapLayer
var _decor: TileMapLayer
var _walls: TileMapLayer
var _boss_entry_dir: Vector2i = Vector2i.ZERO

#------------------------------------------------------------------------------|
func _ready() -> void:
	if multiplayer.multiplayer_peer == null:
		rng.randomize()
		generate()
		return

	if multiplayer.is_server():
		rpc("rpc_generate", randi())

#------------------------------------------------------------------------------|
@rpc("authority", "call_local", "reliable")
func rpc_generate(seed_value: int) -> void:
	rng.seed = seed_value
	generate()

#------------------------------------------------------------------------------|
func generate() -> void:
	biome = DungeonTiles.biome_for_floor(dungeon_level)
	_create_layers()
	var path: Array[Vector2i] = _build_path()
	_layout_rooms(path)
	_connect_rooms(path)
	_collect_doors()
	_add_pillars()
	var faces := DungeonTiles.paint(_ground, _walls, floor_cells, biome, rng)
	_decorate(faces)
	_populate_rooms(path)
	DungeonAtmosphere.build(self, biome, _painted_bounds())
	generation_complete.emit()

#------------------------------------------------------------------------------|
func _create_layers() -> void:
	var tile_set := DungeonTiles.get_tile_set()
	_ground = _make_layer("Ground", tile_set, -12)
	_decor = _make_layer("Decor", tile_set, -11)
	_walls = _make_layer("Walls", tile_set, -10)

func _make_layer(layer_name: String, tile_set: TileSet, z: int) -> TileMapLayer:
	var layer := TileMapLayer.new()
	layer.name = layer_name
	layer.tile_set = tile_set
	layer.z_index = z
	# Godot applies at most 16 lights to one drawn item; smaller tile chunks
	# keep torches / spells / players from dropping out (flickering off).
	layer.rendering_quadrant_size = 8
	add_child(layer)
	return layer

#------------------------------------------------------------------------------|
func _build_path() -> Array[Vector2i]:
	var directions: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
	var path: Array[Vector2i] = [Vector2i.ZERO]
	var occupied := {Vector2i.ZERO: true}
	var current := Vector2i.ZERO

	# entrance + general rooms + boss + exit
	while path.size() < general_room_count + 3:
		var moved := false
		for dir in _shuffled(directions):
			var next: Vector2i = current + dir
			if not occupied.has(next):
				occupied[next] = true
				path.append(next)
				current = next
				moved = true
				break
		if not moved:
			# Every neighbor of `current` is taken; branch off from a random
			# earlier room in the path instead of getting stuck.
			current = path[rng.randi_range(0, path.size() - 1)]

	return path

#------------------------------------------------------------------------------|
func _shuffled(arr: Array) -> Array:
	var result := arr.duplicate()
	for i in range(result.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = result[i]
		result[i] = result[j]
		result[j] = tmp
	return result

#------------------------------------------------------------------------------|
func _room_type_at(index: int, count: int) -> Room.RoomType:
	if index == 0:
		return Room.RoomType.ENTRANCE
	if index == count - 1:
		return Room.RoomType.EXIT
	if index == count - 2:
		return Room.RoomType.BOSS
	return Room.RoomType.GENERAL

func _roll_size(type: Room.RoomType) -> Vector2i:
	match type:
		Room.RoomType.ENTRANCE:
			return entrance_room_size
		Room.RoomType.EXIT:
			return exit_room_size
		Room.RoomType.BOSS:
			return boss_room_size
	return Vector2i(rng.randi_range(general_room_min.x, general_room_max.x),
		rng.randi_range(general_room_min.y, general_room_max.y))

#------------------------------------------------------------------------------|
func _layout_rooms(path: Array[Vector2i]) -> void:
	var sizes := {}
	var col_width := {}
	var row_height := {}
	for i in path.size():
		var coord := path[i]
		var size := _roll_size(_room_type_at(i, path.size()))
		sizes[coord] = size
		col_width[coord.x] = maxi(col_width.get(coord.x, 0), size.x)
		row_height[coord.y] = maxi(row_height.get(coord.y, 0), size.y)

	var col_start := _slot_starts(col_width, SLOT_GAP.x)
	var row_start := _slot_starts(row_height, SLOT_GAP.y)

	for i in path.size():
		var coord := path[i]
		var size: Vector2i = sizes[coord]
		var type := _room_type_at(i, path.size())
		var slack := Vector2i(col_width[coord.x] - size.x, row_height[coord.y] - size.y)
		var origin := Vector2i(col_start[coord.x] + rng.randi_range(0, slack.x),
			row_start[coord.y] + rng.randi_range(0, slack.y))

		var room := Room.new()
		room.name = "Room_%d_%d" % [coord.x, coord.y]
		room.room_type = type
		room.rect_tiles = Rect2i(origin, size)
		room.position = room.world_rect().get_center()
		add_child(room)
		rooms[coord] = room
		_carve(room.rect_tiles)

	var boss_index := path.size() - 2
	_boss_entry_dir = path[boss_index - 1] - path[boss_index]

static func _slot_starts(extent: Dictionary, gap: int) -> Dictionary:
	var keys := extent.keys()
	keys.sort()
	var starts := {}
	var at := 0
	for key in keys:
		starts[key] = at
		at += extent[key] + gap
	return starts

func _carve(rect: Rect2i) -> void:
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			floor_cells[Vector2i(x, y)] = true

#------------------------------------------------------------------------------|
func _connect_rooms(path: Array[Vector2i]) -> void:
	for i in range(path.size() - 1):
		var a: Room = rooms[path[i]]
		var b: Room = rooms[path[i + 1]]
		var delta: Vector2i = path[i + 1] - path[i]
		# Always carve from the left/top room to the right/bottom one.
		if delta == Vector2i.LEFT or delta == Vector2i.UP:
			_carve_corridor(b, a, delta.x != 0)
		else:
			_carve_corridor(a, b, delta.x != 0)

## `first` is left of (horizontal) or above (vertical) `second`.
func _carve_corridor(first: Room, second: Room, horizontal: bool) -> void:
	var axis := 1 if horizontal else 0 # axis the door position varies on
	var range_a := _door_range(first, "east" if horizontal else "south")
	var range_b := _door_range(second, "west" if horizontal else "north")
	var overlap := Vector2i(maxi(range_a.x, range_b.x), mini(range_a.y, range_b.y))
	var door_a: int
	var door_b: int
	if overlap.x <= overlap.y:
		door_a = rng.randi_range(overlap.x, overlap.y)
		door_b = door_a
	else:
		door_a = rng.randi_range(range_a.x, range_a.y)
		door_b = rng.randi_range(range_b.x, range_b.y)

	# Along the corridor: from just outside `first` to just outside `second`.
	var start: int = first.rect_tiles.end[1 - axis]
	var finish: int = second.rect_tiles.position[1 - axis] - 1
	var jog := (start + finish) / 2
	if finish - start >= 6:
		jog = rng.randi_range(start + 2, finish - 2)

	if horizontal:
		_carve_span(Vector2i(start, door_a), Vector2i(jog, door_a))
		_carve_span(Vector2i(jog, door_a), Vector2i(jog, door_b))
		_carve_span(Vector2i(jog, door_b), Vector2i(finish, door_b))
	else:
		_carve_span(Vector2i(door_a, start), Vector2i(door_a, jog))
		_carve_span(Vector2i(door_a, jog), Vector2i(door_b, jog))
		_carve_span(Vector2i(door_b, jog), Vector2i(door_b, finish))

## Range for the corridor's center line on `side` of `room`, so the 3-wide
## corridor stays within the wall. The boss room keeps doors on its other
## sides out of the safe zone, so nobody sneaks past the fight.
func _door_range(room: Room, side: String) -> Vector2i:
	var r := room.rect_tiles
	var horizontal_side := side == "north" or side == "south"
	var lo: int = (r.position.x if horizontal_side else r.position.y) + CORRIDOR_HALF_WIDTH + 1
	var hi: int = (r.end.x if horizontal_side else r.end.y) - CORRIDOR_HALF_WIDTH - 2
	if room.room_type == Room.RoomType.BOSS and SIDES.get(_boss_entry_dir) != side:
		var keep_clear := safe_zone_depth + 3
		match _boss_entry_dir:
			Vector2i.LEFT:
				if horizontal_side: lo = maxi(lo, r.position.x + keep_clear)
			Vector2i.RIGHT:
				if horizontal_side: hi = mini(hi, r.end.x - 1 - keep_clear)
			Vector2i.UP:
				if not horizontal_side: lo = maxi(lo, r.position.y + keep_clear)
			Vector2i.DOWN:
				if not horizontal_side: hi = mini(hi, r.end.y - 1 - keep_clear)
	if hi < lo:
		var mid := (lo + hi) / 2
		return Vector2i(mid, mid)
	return Vector2i(lo, hi)

## Carves a 3-wide straight corridor segment between two center points.
func _carve_span(from: Vector2i, to: Vector2i) -> void:
	var low := Vector2i(mini(from.x, to.x), mini(from.y, to.y)) - Vector2i.ONE * CORRIDOR_HALF_WIDTH
	var high := Vector2i(maxi(from.x, to.x), maxi(from.y, to.y)) + Vector2i.ONE * CORRIDOR_HALF_WIDTH
	_carve(Rect2i(low, high - low + Vector2i.ONE))

#------------------------------------------------------------------------------|
## Door cells: floor cells on the ring just outside a room's interior.
func _collect_doors() -> void:
	for room: Room in rooms.values():
		var r := room.rect_tiles
		for x in range(r.position.x, r.end.x):
			_check_door(room, Vector2i(x, r.position.y - 1), "north")
			_check_door(room, Vector2i(x, r.end.y), "south")
		for y in range(r.position.y, r.end.y):
			_check_door(room, Vector2i(r.position.x - 1, y), "west")
			_check_door(room, Vector2i(r.end.x, y), "east")

func _check_door(room: Room, cell: Vector2i, side: String) -> void:
	if floor_cells.has(cell):
		room.door_cells.append(cell)
		if not side in room.door_sides:
			room.door_sides.append(side)

func _near_door(room: Room, cell: Vector2i, distance: int) -> bool:
	for door in room.door_cells:
		if absi(door.x - cell.x) <= distance and absi(door.y - cell.y) <= distance:
			return true
	return false

#------------------------------------------------------------------------------|
## Big general rooms get 2 or 4 pillars (2 tiles tall) for cover.
func _add_pillars() -> void:
	for room: Room in rooms.values():
		var r := room.rect_tiles
		if room.room_type != Room.RoomType.GENERAL or r.size.x < pillar_min_room_width or r.size.y < 11:
			continue
		if rng.randf() < 0.3:
			continue
		var xs := [r.position.x + r.size.x / 4, r.end.x - 1 - r.size.x / 4]
		var ys := [r.position.y + r.size.y / 3 - 1, r.end.y - 1 - r.size.y / 3]
		var four := r.size.y >= 14 and rng.randf() < 0.6
		var spots: Array[Vector2i] = []
		for x in xs:
			if four:
				for y in ys:
					spots.append(Vector2i(x, y))
			else:
				spots.append(Vector2i(x, r.position.y + r.size.y / 2 - 1))
		for spot in spots:
			if _near_door(room, spot, 3) or _near_door(room, spot + Vector2i.DOWN, 3):
				continue
			for cell in [spot, spot + Vector2i.DOWN]:
				floor_cells.erase(cell)
				_pillar_cells[cell] = true

#------------------------------------------------------------------------------|
func _decorate(faces: Dictionary) -> void:
	var torch_color: Color = DungeonAtmosphere.TORCH_COLOR[biome]
	var decoration := Node2D.new()
	decoration.name = "Decoration"
	add_child(decoration)

	for room: Room in rooms.values():
		var r := room.rect_tiles
		var world := room.world_rect()
		# Wall torches along the north wall, spaced out, not over doors.
		var spacing := 7 if room.room_type == Room.RoomType.BOSS else 8
		var x := r.position.x + 2 + rng.randi_range(0, 2)
		while x < r.end.x - 2:
			var cell := Vector2i(x, r.position.y - 1)
			if faces.has(cell) and DungeonTiles.is_lower_face(faces[cell]):
				decoration.add_child(DungeonTorch.create(_cell_center(cell) + Vector2(0, -2), torch_color))
			x += spacing

		DungeonAtmosphere.add_dust(decoration, world)

		var rays := 0
		match room.room_type:
			Room.RoomType.BOSS:
				rays = 2
			Room.RoomType.ENTRANCE:
				rays = 1
			Room.RoomType.GENERAL:
				rays = 1 if r.size.x >= 14 and rng.randf() < 0.45 else 0
		# Each ray gets its own slice of the room's width, so they never overlap.
		var ray_width := 110.0
		var slots := mini(rays, int(world.size.x / (ray_width + 40.0)))
		for i in slots:
			var slice := world.size.x / slots
			var ray_x := world.position.x + slice * i + rng.randf_range(0.0, maxf(slice - ray_width, 0.0))
			DungeonAtmosphere.add_god_ray(decoration, Vector2(ray_x, world.position.y - 20.0))

		if biome != DungeonTiles.Biome.STONE and room.room_type != Room.RoomType.BOSS:
			_add_patches(room)


func _add_patches(room: Room) -> void:
	var r := room.rect_tiles
	var taken := {}
	var count := clampi(r.get_area() / 60, 1, 5)
	for i in count * 3:
		if count <= 0:
			break
		var size := Vector2i(rng.randi_range(1, 5), rng.randi_range(1, 4))
		var pos := Vector2i(rng.randi_range(r.position.x + 1, maxi(r.position.x + 1, r.end.x - 1 - size.x)),
			rng.randi_range(r.position.y + 1, maxi(r.position.y + 1, r.end.y - 1 - size.y)))
		var patch := Rect2i(pos, size)
		var ok := true
		for y in range(patch.position.y - 1, patch.end.y + 1):
			for x in range(patch.position.x - 1, patch.end.x + 1):
				var c := Vector2i(x, y)
				if taken.has(c) or not floor_cells.has(c):
					ok = false
		if not ok:
			continue
		for y in range(patch.position.y, patch.end.y):
			for x in range(patch.position.x, patch.end.x):
				taken[Vector2i(x, y)] = true
		DungeonTiles.paint_patch(_decor, patch, biome)
		count -= 1

func _cell_center(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * TILE

func _painted_bounds() -> Rect2:
	var used := _walls.get_used_rect()
	return Rect2(Vector2(used.position) * TILE, Vector2(used.size) * TILE)

#------------------------------------------------------------------------------|
func _populate_rooms(path: Array[Vector2i]) -> void:
	for coord in path:
		var room: Room = rooms[coord]
		match room.room_type:
			Room.RoomType.ENTRANCE:
				_add_player_spawns(room)
			Room.RoomType.GENERAL:
				_add_enemy_spawns(room)
				_spawn_enemies(room)
			Room.RoomType.BOSS:
				_build_boss_room(room)
			Room.RoomType.EXIT:
				_build_stairs(room)

	var player_spawner := get_parent().get_node_or_null("PlayerSpawner")
	if player_spawner and rooms.has(path[0]):
		player_spawner.spawn_points = rooms[path[0]].get_player_spawn_points()

func _add_player_spawns(room: Room) -> void:
	var center := room.world_rect().get_center()
	for offset in [Vector2(-16, -12), Vector2(16, -12), Vector2(-16, 12), Vector2(16, 12)]:
		room.add_point("PlayerSpawnPoints", center + offset)

func _add_enemy_spawns(room: Room) -> void:
	var r := room.rect_tiles
	var candidates: Array = []
	for y in range(r.position.y + 2, r.end.y - 2):
		for x in range(r.position.x + 2, r.end.x - 2):
			var cell := Vector2i(x, y)
			if not floor_cells.has(cell) or _near_pillar(cell) or _near_door(room, cell, 3):
				continue
			candidates.append(cell)
	var chosen: Array[Vector2i] = []
	for cell: Vector2i in _shuffled(candidates):
		var spaced := true
		for other in chosen:
			if absi(other.x - cell.x) < 3 and absi(other.y - cell.y) < 3:
				spaced = false
				break
		if spaced:
			chosen.append(cell)
		if chosen.size() >= 8:
			break
	for cell in chosen:
		room.add_point("EnemySpawnPoints", _cell_center(cell))

func _near_pillar(cell: Vector2i) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if _pillar_cells.has(cell + Vector2i(dx, dy)):
				return true
	return false

#------------------------------------------------------------------------------|
func _spawn_enemies(room: Room) -> void:
	var spawn_points := room.get_enemy_spawn_points()
	if enemy_scenes.is_empty() or spawn_points.is_empty():
		return
	var extra := 0
	if extra_enemy_every_floors > 0:
		extra = mini(floori(float(dungeon_level - 1) / extra_enemy_every_floors), max_extra_enemies)
	for i in enemies_per_room + extra:
		var scene: PackedScene = enemy_scenes[rng.randi_range(0, enemy_scenes.size() - 1)]
		var enemy := scene.instantiate()
		# Explicit names keep node paths identical on every peer; Godot's
		# auto-generated "@Name@123" names for duplicates are not.
		enemy.name = "Enemy_%d" % i
		if "level" in enemy:
			enemy.level = dungeon_level
		room.add_child(enemy)
		# Spawn points are already shuffled and spaced out.
		enemy.global_position = spawn_points[i % spawn_points.size()].global_position

#------------------------------------------------------------------------------|
## Boss room: safe zone at the entrance (marked by braziers and a rune line),
## the boss on the far side. BossArena starts the fight and seals the doors.
func _build_boss_room(room: Room) -> void:
	var world := room.world_rect()
	var depth := safe_zone_depth * TILE
	var safe := world
	var boss_at := world.get_center()
	match _boss_entry_dir:
		Vector2i.LEFT:
			safe.size.x = depth
			boss_at.x = world.position.x + world.size.x * 0.72
		Vector2i.RIGHT:
			safe.position.x = world.end.x - depth
			safe.size.x = depth
			boss_at.x = world.position.x + world.size.x * 0.28
		Vector2i.UP:
			safe.size.y = depth
			boss_at.y = world.position.y + world.size.y * 0.72
		_:
			safe.position.y = world.end.y - depth
			safe.size.y = depth
			boss_at.y = world.position.y + world.size.y * 0.28

	if biome != DungeonTiles.Biome.STONE:
		# Stone slabs under the safe zone, so it reads as a different place.
		var cells: Array = []
		var allowed := {}
		for y in range(floori(safe.position.y / TILE), floori(safe.end.y / TILE)):
			for x in range(floori(safe.position.x / TILE), floori(safe.end.x / TILE)):
				var cell := Vector2i(x, y)
				if floor_cells.has(cell):
					cells.append(cell)
					allowed[cell] = true
		DungeonTiles.paint_slabs(_ground, cells, allowed, rng)

	var torch_color: Color = DungeonAtmosphere.TORCH_COLOR[biome]
	var inner_corners := _safe_zone_inner_corners(safe)
	for corner in inner_corners:
		var brazier := DungeonTorch.create(Vector2.ZERO, torch_color, true, 0.45)
		room.add_child(brazier)
		brazier.global_position = corner # the room node sits at the room's center

	var boss: Node2D = null
	if boss_scene:
		boss = boss_scene.instantiate()
		boss.name = "Boss"
		if "level" in boss:
			boss.level = dungeon_level
		if not boss_definitions.is_empty() and "definition" in boss:
			boss.definition = boss_definitions[(maxi(dungeon_level, 1) - 1) % boss_definitions.size()]
		if "arena_rect" in boss:
			boss.arena_rect = world.grow(-12.0)
		room.add_child(boss)
		boss.global_position = boss_at

	var barriers: Array[Rect2] = []
	for cell in room.door_cells:
		barriers.append(Rect2(Vector2(cell) * TILE, Vector2(TILE, TILE)))
	var arena := BossArena.new()
	arena.name = "BossArena"
	arena.setup(world, safe, _boss_entry_dir, barriers, boss)
	room.add_child(arena)

## The two corners of the safe zone on its arena side (brazier spots).
func _safe_zone_inner_corners(safe: Rect2) -> Array[Vector2]:
	var inset := 12.0
	match _boss_entry_dir:
		Vector2i.LEFT:
			return [Vector2(safe.end.x - inset, safe.position.y + inset + 8), Vector2(safe.end.x - inset, safe.end.y - inset)]
		Vector2i.RIGHT:
			return [Vector2(safe.position.x + inset, safe.position.y + inset + 8), Vector2(safe.position.x + inset, safe.end.y - inset)]
		Vector2i.UP:
			return [Vector2(safe.position.x + inset, safe.end.y - inset), Vector2(safe.end.x - inset, safe.end.y - inset)]
	return [Vector2(safe.position.x + inset, safe.position.y + inset + 8), Vector2(safe.end.x - inset, safe.position.y + inset + 8)]

#------------------------------------------------------------------------------|
func _build_stairs(room: Room) -> void:
	var center := room.world_rect().get_center()
	var stairs := StairsExit.new()
	stairs.name = "StairsArea"
	stairs.collision_layer = 0
	stairs.collision_mask = 2 # players
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(40, 40)
	shape.shape = rect
	stairs.add_child(shape)
	room.add_child(stairs)
	stairs.global_position = center
	stairs.body_entered.connect(stairs._on_body_entered)
	stairs.body_exited.connect(stairs._on_body_exited)
	stairs.stairs_activated.connect(_on_stairs_activated)

	var visual := StairsVisual.new()
	room.add_child(visual)
	visual.global_position = center

#------------------------------------------------------------------------------|
func _on_stairs_activated() -> void:
	exit_reached.emit()
	get_parent().level_complete.emit()
