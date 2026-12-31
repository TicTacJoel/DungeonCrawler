extends Node2D

signal level_complete
## Server: every player in this level is downed at once. With a single
## player that's simply game over (nobody can revive them).
signal party_wiped(player_count: int)

var _wiped: bool = false

@onready var players_container: Node2D = $PlayersContainer
@onready var player_spawner: MultiplayerSpawner = $PlayerSpawner

@export var key_door: KeyDoor

func _enter_tree() -> void:
	# Spell deliveries parent their projectiles/areas here (SpellDelivery.world_of).
	add_to_group("level")

func _ready() -> void:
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
