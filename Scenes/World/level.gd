extends Node2D

signal level_complete
## Server: every player in this level is downed at once. With a single
## player that's simply game over (nobody can revive them).
signal party_wiped(player_count: int)

var _wiped: bool = false

@onready var players_container: Node2D = $PlayersContainer
@onready var player_spawner: MultiplayerSpawner = $PlayerSpawner

@export var key_door: KeyDoor
## Floor of the run (set by the menu before this enters the tree). Handed to
## the DungeonGenerator, which scales enemy level and count by it.
@export var dungeon_level: int = 1

const FLOOR_BANNER_TIME := 2.0

func _enter_tree() -> void:
	# Spell deliveries parent their projectiles/areas here (SpellDelivery.world_of).
	add_to_group("level")
	# Children's _ready() runs after this, so the generator sees the floor
	# before it generates.
	var generator := get_node_or_null("DungeonGenerator")
	if generator and "dungeon_level" in generator:
		generator.dungeon_level = dungeon_level

func _ready() -> void:
	_show_floor_ui()
	if not multiplayer.is_server():
		return
	multiplayer.peer_disconnected.connect(delete_player)
	
	# add late joiners to the game
	#multiplayer.peer_connected.connect(add_player)
	
	for id in multiplayer.get_peers():
		add_player(id)
	
	add_player(1) # add server
	
	#key_door.all_players_finished.connect(_on_all_players_finished)

func _exit_tree():
	if multiplayer.multiplayer_peer == null:
		return
	if not multiplayer.is_server():
		return
	multiplayer.peer_disconnected.disconnect(delete_player)

## Server: watch for a party wipe (players are replicated with is_downed).
func _process(_delta: float) -> void:
	if _wiped or multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	# The local player's camera also lives in PlayersContainer: count players only.
	var players := players_container.get_children().filter(func(child): return child.is_in_group("player"))
	if players.is_empty():
		return
	for player in players:
		if player.get("is_downed") != true:
			return
	_wiped = true
	party_wiped.emit(players.size())

func add_player(id):
	player_spawner.spawn(id)

func delete_player(id):
	# if there is no player with this id anymore -> do nothing
	if not players_container.has_node(str(id)):
		return
	players_container.get_node(str(id)).queue_free()

func _on_all_players_finished():
	key_door.all_players_finished.disconnect(_on_all_players_finished)
	level_complete.emit()

#------------------------------------------------------------------------------|
## A big "Floor N" banner that fades out, plus a small label that stays in
## the top-right corner. Only for generated dungeons (they have a generator).
func _show_floor_ui() -> void:
	var ui := get_node_or_null("UI") as CanvasLayer
	if not ui or not has_node("DungeonGenerator"):
		return

	var corner := Label.new()
	corner.text = "Floor %d" % dungeon_level
	corner.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 6)
	corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	corner.add_theme_font_size_override("font_size", 12)
	corner.add_theme_color_override("font_color", Color(0.85, 0.82, 0.7))
	corner.add_theme_color_override("font_outline_color", Color.BLACK)
	corner.add_theme_constant_override("outline_size", 3)
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(corner)

	var banner := Label.new()
	banner.text = "Floor %d" % dungeon_level
	banner.set_anchors_preset(Control.PRESET_FULL_RECT)
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner.add_theme_font_size_override("font_size", 32)
	banner.add_theme_color_override("font_color", Color(0.95, 0.88, 0.65))
	banner.add_theme_color_override("font_outline_color", Color.BLACK)
	banner.add_theme_constant_override("outline_size", 6)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(banner)
	var tween := banner.create_tween()
	tween.tween_interval(FLOOR_BANNER_TIME * 0.6)
	tween.tween_property(banner, "modulate:a", 0.0, FLOOR_BANNER_TIME * 0.4)
	tween.tween_callback(banner.queue_free)
