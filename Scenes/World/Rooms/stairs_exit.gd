extends Area2D
class_name StairsExit

## Descending requires at least n-1 of the n players still standing (not
## downed) in the stairwell at once; solo, or with one survivor, that's one
## player. This is a live headcount, not a ratchet: leaving the area or
## getting downed lowers the count again.

signal stairs_activated

var _bodies_in_area: Dictionary = {}
var _activated: bool = false

#------------------------------------------------------------------------------|
func _on_body_entered(body: Node2D) -> void:
	if not _is_server():
		return
	if not body.is_in_group("player"):
		return
	_bodies_in_area[body.get_instance_id()] = body
	_check_threshold()

#------------------------------------------------------------------------------|
func _on_body_exited(body: Node2D) -> void:
	if not _is_server():
		return
	_bodies_in_area.erase(body.get_instance_id())

#------------------------------------------------------------------------------|
## body_exited also fires while the level is being torn down, when this node
## is already out of the tree and `multiplayer` is null.
func _is_server() -> bool:
	return is_inside_tree() and multiplayer.is_server()

#------------------------------------------------------------------------------|
## Also re-checked every frame: a teammate going down (or being revived)
## changes the requirement while everyone stays put.
func _physics_process(_delta: float) -> void:
	if not _activated and not _bodies_in_area.is_empty() and _is_server():
		_check_threshold()

#------------------------------------------------------------------------------|
func _check_threshold() -> void:
	if _activated:
		return
	var standing := 0
	for player in get_tree().get_nodes_in_group("player"):
		if player.get("is_downed") != true:
			standing += 1
	var standing_here := 0
	for body in _bodies_in_area.values():
		if is_instance_valid(body) and body.get("is_downed") != true:
			standing_here += 1
	var required: int = maxi(1, standing - 1)
	if standing_here >= required:
		_activated = true
		# Deferred: listeners swap out the whole level, which must not happen
		# in the middle of a physics callback.
		stairs_activated.emit.call_deferred()
