class_name DungeonTiles
extends RefCounted

## Builds the dungeon TileSet from the three environment sheets and paints a
## generated layout into TileMapLayers.
##
## - Walls always come from Gray_Stone_Slabs (3/4 view): every floor cell
##   with a non-floor cell above gets a two tile high face with a wall top
##   above it; the other sides get thin rims into black void.
## - The ground comes from the floor's biome: stone slabs, or plain grass /
##   sand with dirt / mud patches from the same sheet.
## Walls collide on the Environment layer (1) and the void side of the wall
## tiles occludes light, so torches and player lights stop at walls.

enum Biome { GRASS, SAND, STONE }

const TILE := 16

const STONE_SOURCE := 0
const GRASS_SOURCE := 1
const SAND_SOURCE := 2
const TEXTURES := {
	STONE_SOURCE: "res://Assets/Sprites/Environment/Gray_Stone_Slabs.png",
	GRASS_SOURCE: "res://Assets/Sprites/Environment/Tileset_Grass.png",
	SAND_SOURCE: "res://Assets/Sprites/Environment/TileSet_Sand.png",
}

# --- Gray_Stone_Slabs (5 x 7) ---
const VOID := Vector2i(1, 0)
const WALL_TOP: Array[Vector2i] = [Vector2i(2, 0), Vector2i(3, 0), Vector2i(4, 0)] # left end, middle, right end
const WALL_FACE_UPPER: Array[Vector2i] = [Vector2i(2, 1), Vector2i(3, 1), Vector2i(4, 1)]
const WALL_FACE_LOWER: Array[Vector2i] = [Vector2i(2, 2), Vector2i(3, 2), Vector2i(4, 2)]
const PILLAR_TOP := Vector2i(1, 1)
const PILLAR_FACE := Vector2i(1, 2)
## Rims: thin wall edge on the floor side, black on the void side.
const RIM_FLOOR_EAST := Vector2i(0, 2)
const RIM_FLOOR_WEST := Vector2i(0, 3)
const RIM_FLOOR_NORTH := Vector2i(0, 5)
const RIM_FLOOR_UP_LEFT := Vector2i(0, 4)
const RIM_FLOOR_UP_RIGHT := Vector2i(0, 6)
const SLAB_SMALL: Array[Vector2i] = [Vector2i(1, 3), Vector2i(2, 3), Vector2i(1, 4), Vector2i(2, 4)]
const SLAB_BIG: Array[Vector2i] = [Vector2i(3, 3), Vector2i(1, 5), Vector2i(3, 5)] # top-left of a 2x2

# --- Grass / sand sheets (6 x 4, same layout) ---
const GROUND_PLAIN := Vector2i(4, 3)
const PATCH_SINGLE := Vector2i(0, 3)
const PATCH_V: Array[Vector2i] = [Vector2i(0, 0), Vector2i(0, 1), Vector2i(0, 2)] # top, middle, bottom
const PATCH_H: Array[Vector2i] = [Vector2i(1, 3), Vector2i(2, 3), Vector2i(3, 3)] # left, middle, right
## 3x3 patch border; index [row][column].
const PATCH_BOX := [
	[Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)],
	[Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1)],
	[Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 2)],
]

## Alternative tiles of GROUND_PLAIN: 0 as is, 1 flip h, 2 flip v, 3 both.
const PLAIN_ALTERNATIVES := 4

const HALF := TILE * 0.5

static var _tile_set: TileSet

#------------------------------------------------------------------------------|
static func biome_for_floor(floor_number: int) -> Biome:
	# Floor 1 grass, 2 sand, 3 stone, then around again.
	return ((maxi(floor_number, 1) - 1) % 3) as Biome

static func ground_source(biome: Biome) -> int:
	match biome:
		Biome.GRASS:
			return GRASS_SOURCE
		Biome.SAND:
			return SAND_SOURCE
	return STONE_SOURCE

#------------------------------------------------------------------------------|
static func get_tile_set() -> TileSet:
	if _tile_set:
		return _tile_set
	var tile_set := TileSet.new()
	tile_set.tile_size = Vector2i(TILE, TILE)
	tile_set.add_physics_layer()
	tile_set.set_physics_layer_collision_layer(0, 1) # Environment
	tile_set.set_physics_layer_collision_mask(0, 0)
	tile_set.add_occlusion_layer()
	tile_set.set_occlusion_layer_light_mask(0, 1)

	for source_id in TEXTURES:
		var source := TileSetAtlasSource.new()
		source.texture = load(TEXTURES[source_id])
		source.texture_region_size = Vector2i(TILE, TILE)
		tile_set.add_source(source, source_id)
		var grid: Vector2i = source.get_atlas_grid_size()
		for y in grid.y:
			for x in grid.x:
				source.create_tile(Vector2i(x, y))

	var stone: TileSetAtlasSource = tile_set.get_source(STONE_SOURCE) as TileSetAtlasSource
	var full := _rect(-HALF, -HALF, HALF, HALF)
	for coords in WALL_TOP + WALL_FACE_UPPER + WALL_FACE_LOWER + [PILLAR_TOP, PILLAR_FACE]:
		_set_solid(stone, coords, null)
	_set_solid(stone, VOID, full)
	# Occlude only the black half of the rims so the visible edge stays lit.
	_set_solid(stone, RIM_FLOOR_EAST, _rect(-HALF, -HALF, 0, HALF))
	_set_solid(stone, RIM_FLOOR_WEST, _rect(0, -HALF, HALF, HALF))
	_set_solid(stone, RIM_FLOOR_NORTH, _rect(-HALF, 0, HALF, HALF))
	_set_solid(stone, RIM_FLOOR_UP_LEFT, PackedVector2Array([
		Vector2(0, -HALF), Vector2(HALF, -HALF), Vector2(HALF, HALF),
		Vector2(-HALF, HALF), Vector2(-HALF, 0), Vector2(0, 0)]))
	_set_solid(stone, RIM_FLOOR_UP_RIGHT, PackedVector2Array([
		Vector2(-HALF, -HALF), Vector2(0, -HALF), Vector2(0, 0),
		Vector2(HALF, 0), Vector2(HALF, HALF), Vector2(-HALF, HALF)]))

	# Flipped variants of the plain ground so big areas don't look tiled.
	for source_id in [GRASS_SOURCE, SAND_SOURCE]:
		var source: TileSetAtlasSource = tile_set.get_source(source_id) as TileSetAtlasSource
		for alt in range(1, PLAIN_ALTERNATIVES):
			var id: int = source.create_alternative_tile(GROUND_PLAIN)
			var data: TileData = source.get_tile_data(GROUND_PLAIN, id)
			data.flip_h = (alt & 1) != 0
			data.flip_v = (alt & 2) != 0

	_tile_set = tile_set
	return tile_set

static func _rect(x0: float, y0: float, x1: float, y1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])

static func _set_solid(source: TileSetAtlasSource, coords: Vector2i, occluder: Variant) -> void:
	var data: TileData = source.get_tile_data(coords, 0)
	data.add_collision_polygon(0)
	data.set_collision_polygon_points(0, 0, _rect(-HALF, -HALF, HALF, HALF))
	if occluder is PackedVector2Array:
		var polygon := OccluderPolygon2D.new()
		polygon.polygon = occluder
		data.set_occluder_polygons_count(0, 1)
		data.set_occluder_polygon(0, 0, polygon)

#------------------------------------------------------------------------------|
## Paints ground under every floor cell and all walls around them.
## `floor_cells`: Dictionary Vector2i -> true. Returns the wall face cells
## (Vector2i -> atlas coords), used for placing torches.
static func paint(ground: TileMapLayer, walls: TileMapLayer, floor_cells: Dictionary,
		biome: Biome, rng: RandomNumberGenerator) -> Dictionary:
	_paint_ground(ground, floor_cells, biome, rng)
	return _paint_walls(walls, floor_cells)

static func _paint_ground(ground: TileMapLayer, floor_cells: Dictionary, biome: Biome,
		rng: RandomNumberGenerator) -> void:
	if biome == Biome.STONE:
		paint_slabs(ground, floor_cells.keys(), floor_cells, rng)
		return
	var source := ground_source(biome)
	for cell in floor_cells:
		ground.set_cell(cell, source, GROUND_PLAIN, rng.randi_range(0, PLAIN_ALTERNATIVES - 1))

## Stone slab floor: big 2x2 slabs where they fit, small ones elsewhere.
static func paint_slabs(ground: TileMapLayer, cells: Array, allowed: Dictionary,
		rng: RandomNumberGenerator) -> void:
	var sorted := cells.duplicate()
	sorted.sort_custom(func(a: Vector2i, b: Vector2i): return a.y < b.y or (a.y == b.y and a.x < b.x))
	var used := {}
	for cell: Vector2i in sorted:
		if used.has(cell):
			continue
		var block: Array[Vector2i] = [cell, cell + Vector2i(1, 0), cell + Vector2i(0, 1), cell + Vector2i(1, 1)]
		var fits := rng.randf() < 0.45
		for c in block:
			if not allowed.has(c) or used.has(c):
				fits = false
		if fits:
			var origin: Vector2i = SLAB_BIG[rng.randi_range(0, SLAB_BIG.size() - 1)]
			for c in block:
				ground.set_cell(c, STONE_SOURCE, origin + (c - cell))
				used[c] = true
		else:
			ground.set_cell(cell, STONE_SOURCE, SLAB_SMALL[rng.randi_range(0, SLAB_SMALL.size() - 1)])
			used[cell] = true

## A dirt / mud patch of any size from the biome's patch tiles (decor layer).
static func paint_patch(decor: TileMapLayer, rect: Rect2i, biome: Biome) -> void:
	if biome == Biome.STONE:
		return
	var source := ground_source(biome)
	var w := rect.size.x
	var h := rect.size.y
	for y in h:
		for x in w:
			var coords: Vector2i
			if w == 1 and h == 1:
				coords = PATCH_SINGLE
			elif w == 1:
				coords = PATCH_V[_edge_index(y, h)]
			elif h == 1:
				coords = PATCH_H[_edge_index(x, w)]
			else:
				coords = PATCH_BOX[_edge_index(y, h)][_edge_index(x, w)]
			decor.set_cell(rect.position + Vector2i(x, y), source, coords)

static func _edge_index(i: int, count: int) -> int:
	if i == 0:
		return 0
	return 2 if i == count - 1 else 1

#------------------------------------------------------------------------------|
static func _paint_walls(walls: TileMapLayer, floor_cells: Dictionary) -> Dictionary:
	# Faces: up to two face tiles and a wall top above every floor cell that
	# has no floor above it.
	var kind := {} # cell -> 0 lower face, 1 upper face, 2 top
	for cell: Vector2i in floor_cells:
		var above := cell + Vector2i.UP
		if floor_cells.has(above):
			continue
		kind[above] = 0
		var above2 := above + Vector2i.UP
		if floor_cells.has(above2):
			continue
		kind[above2] = 1
		var above3 := above2 + Vector2i.UP
		if not floor_cells.has(above3):
			kind[above3] = 2

	var faces := {}
	for cell: Vector2i in kind:
		var k: int = kind[cell]
		var left_same: bool = kind.get(cell + Vector2i.LEFT, -1) == k
		var right_same: bool = kind.get(cell + Vector2i.RIGHT, -1) == k
		var coords: Vector2i
		if not left_same and not right_same:
			# One tile wide (pillars, narrow notches).
			coords = PILLAR_FACE if k == 0 else (PILLAR_TOP if k == 1 else WALL_TOP[1])
		else:
			var column := 1
			if not left_same:
				column = 0
			elif not right_same:
				column = 2
			var row: Array[Vector2i] = WALL_FACE_LOWER if k == 0 else (WALL_FACE_UPPER if k == 1 else WALL_TOP)
			coords = row[column]
		walls.set_cell(cell, STONE_SOURCE, coords)
		faces[cell] = coords

	# Rims and void around floor and faces.
	var solid := func(c: Vector2i) -> bool: return floor_cells.has(c) or kind.has(c)
	var rims := {}
	for cell in floor_cells.keys() + kind.keys():
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var n: Vector2i = cell + Vector2i(dx, dy)
				if not solid.call(n):
					rims[n] = true
	for cell: Vector2i in rims:
		var coords := VOID
		if solid.call(cell + Vector2i.RIGHT):
			coords = RIM_FLOOR_EAST
		elif solid.call(cell + Vector2i.LEFT):
			coords = RIM_FLOOR_WEST
		elif floor_cells.has(cell + Vector2i.UP):
			coords = RIM_FLOOR_NORTH
		elif solid.call(cell + Vector2i(-1, -1)):
			coords = RIM_FLOOR_UP_LEFT
		elif solid.call(cell + Vector2i(1, -1)):
			coords = RIM_FLOOR_UP_RIGHT
		walls.set_cell(cell, STONE_SOURCE, coords)
	return faces

## Lower face cells (the ones touching the floor): where wall torches hang.
static func is_lower_face(coords: Vector2i) -> bool:
	return coords in WALL_FACE_LOWER
