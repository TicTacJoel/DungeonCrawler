extends Node2D
class_name Room

## One room of a generated floor. The DungeonGenerator paints its floor and
## walls into the floor's TileMapLayers and creates this node at the room's
## center to hold what lives in the room: spawn points, enemies, the boss
## arena, the stairs. `rect_tiles` is the walkable interior in tile coords.

enum RoomType {
	ENTRANCE,
	GENERAL,
	BOSS,
	EXIT,
}

@export var room_type: RoomType = RoomType.GENERAL
## Walkable interior in tile coordinates.
var rect_tiles: Rect2i
## Floor cells just outside the interior that corridors run through.
var door_cells: Array[Vector2i] = []
## Which sides have a door: "north" / "south" / "east" / "west".
var door_sides: Array[String] = []

#------------------------------------------------------------------------------|
## Interior in world coordinates.
func world_rect() -> Rect2:
	var tile := float(DungeonTiles.TILE)
	return Rect2(Vector2(rect_tiles.position) * tile, Vector2(rect_tiles.size) * tile)

#------------------------------------------------------------------------------|
func add_point(container_name: String, world_position: Vector2) -> Node2D:
	var container := get_node_or_null(container_name)
	if not container:
		container = Node2D.new()
		container.name = container_name
		add_child(container)
	var point := Node2D.new()
	point.name = "Point_%d" % container.get_child_count()
	container.add_child(point)
	point.global_position = world_position
	return point

#------------------------------------------------------------------------------|
func get_enemy_spawn_points() -> Array[Node2D]:
	return _collect_points("EnemySpawnPoints")

#------------------------------------------------------------------------------|
func get_player_spawn_points() -> Array[Node2D]:
	return _collect_points("PlayerSpawnPoints")

#------------------------------------------------------------------------------|
func _collect_points(container_name: String) -> Array[Node2D]:
	var result: Array[Node2D] = []
	var container := get_node_or_null(container_name)
	if container:
		for child in container.get_children():
			if child is Node2D:
				result.append(child)
	return result
