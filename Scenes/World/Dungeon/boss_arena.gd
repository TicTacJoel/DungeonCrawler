class_name BossArena
extends Node2D

## Runs the boss fight of a boss room (created by the DungeonGenerator).
##  - Players can walk into the safe zone at the entrance (behind the rune
##    line). A standing player crossing the line, or hitting the boss, starts
##    the fight: every door of the room is barred and the boss wakes up.
##    Players still outside are locked out.
##  - If every standing player inside goes down, the doors open again so the
##    others can come in and revive; crossing the line again re-seals them.
##  - The boss dying opens the doors for good.
## The server decides (it sees every player), seal/unseal are RPCs so all
## peers bar the same doors at the same time.

const BAR_COLOR := Color(0.22, 0.2, 0.24)
const RUNE_COLOR := Color(0.55, 0.8, 1.0)
const SEAL_COLOR := Color(1.0, 0.3, 0.2)
const LIGHT_TEXTURE := preload("res://Assets/Sprites/Light/light.png")
const SEAL_SFX := preload("res://Assets/Audio/SFX/Spells/impact_slam.wav")

var room_rect: Rect2
var safe_rect: Rect2
var entry_dir: Vector2i
var barrier_rects: Array[Rect2] = []
var boss: Node2D

var sealed: bool = false
var started: bool = false
var finished: bool = false

var _barriers: Array[StaticBody2D] = []
var _rune_line: Node2D
var _ui: Control
var _time: float = 0.0

#------------------------------------------------------------------------------|
func setup(p_room_rect: Rect2, p_safe_rect: Rect2, p_entry_dir: Vector2i,
		p_barrier_rects: Array[Rect2], p_boss: Node2D) -> void:
	room_rect = p_room_rect
	safe_rect = p_safe_rect
	entry_dir = p_entry_dir
	barrier_rects = p_barrier_rects
	boss = p_boss

func _ready() -> void:
	# Positions below are world coordinates.
	top_level = true
	global_position = Vector2.ZERO
	z_index = 5

	for rect in barrier_rects:
		_barriers.append(_make_barrier(rect))
	_rune_line = _make_rune_line()
	add_child(_rune_line)

	if boss:
		if boss.has_signal("died"):
			boss.died.connect(_on_boss_died)
		if boss.has_signal("provoked"):
			boss.provoked.connect(_on_provoked)

#------------------------------------------------------------------------------|
func _physics_process(_delta: float) -> void:
	if finished or multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	var standing_inside := 0
	var crossed := false
	for player in get_tree().get_nodes_in_group("player"):
		if player.get("is_downed") == true:
			continue
		var at: Vector2 = player.global_position
		if room_rect.has_point(at):
			standing_inside += 1
			if not safe_rect.has_point(at):
				crossed = true
	if not sealed and crossed:
		rpc_seal.rpc()
	elif sealed and standing_inside == 0:
		rpc_unseal.rpc()

func _on_provoked() -> void:
	if not sealed and not finished and multiplayer.is_server():
		rpc_seal.rpc()

#------------------------------------------------------------------------------|
@rpc("authority", "call_local", "reliable")
func rpc_seal() -> void:
	if sealed or finished:
		return
	sealed = true
	_set_barriers(true)
	_push_local_player_inside()
	_play_sfx(0.7)
	for player in get_tree().get_nodes_in_group("player"):
		if player.has_method("camera_shake") and room_rect.grow(32).has_point(player.global_position):
			player.camera_shake(3.0, 0.35)
	if not started:
		started = true
		_rune_line.visible = false
		if is_instance_valid(boss) and boss.has_method("activate"):
			boss.activate()
		_show_boss_ui()

@rpc("authority", "call_local", "reliable")
func rpc_unseal() -> void:
	if not sealed:
		return
	sealed = false
	_set_barriers(false)
	_play_sfx(1.2)

func _on_boss_died(_boss: Node) -> void:
	# die() runs on every peer (rpc_die), so each peer opens its doors itself.
	finished = true
	sealed = false
	_set_barriers(false)
	if is_instance_valid(_ui):
		var tween := _ui.create_tween()
		tween.tween_interval(1.0)
		tween.tween_property(_ui, "modulate:a", 0.0, 1.0)
		tween.tween_callback(_ui.queue_free)

#------------------------------------------------------------------------------|
## A player standing in a doorway when it closes would end up inside the
## bars: their own peer (owner of their position) moves them into the room.
func _push_local_player_inside() -> void:
	for player in get_tree().get_nodes_in_group("player"):
		if player.get("owner_id") != multiplayer.get_unique_id():
			continue
		var at: Vector2 = player.global_position
		for rect in barrier_rects:
			if rect.grow(8.0).has_point(at):
				var inner := room_rect.grow(-12.0)
				player.global_position = at.clamp(inner.position, inner.end)
				break

#------------------------------------------------------------------------------|
func _make_barrier(rect: Rect2) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.collision_layer = 1 # Environment: blocks movement, projectiles and sight
	body.collision_mask = 0
	body.position = rect.get_center()
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = rect.size
	shape.shape = box
	shape.disabled = true
	body.add_child(shape)

	var visual := Node2D.new()
	visual.name = "Bars"
	visual.visible = false
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	visual.material = unshaded
	var size := rect.size
	visual.draw.connect(func(): _draw_bars(visual, size))
	body.add_child(visual)

	var glow := PointLight2D.new()
	glow.name = "Glow"
	glow.texture = LIGHT_TEXTURE
	glow.texture_scale = 0.12
	glow.color = SEAL_COLOR
	glow.energy = 0.7
	glow.enabled = false
	body.add_child(glow)
	add_child(body)
	body.global_position = rect.get_center()
	return body

func _draw_bars(canvas: Node2D, size: Vector2) -> void:
	var half := size * 0.5
	var pulse := 0.6 + 0.4 * sin(_time * 5.0)
	var glow := SEAL_COLOR
	glow.a = 0.25 * pulse
	canvas.draw_rect(Rect2(-half, size), glow)
	# Iron bars every 4 px across the doorway cell, in both directions so
	# any door side looks barred.
	for x in range(0, int(size.x), 4):
		canvas.draw_rect(Rect2(-half.x + x + 1, -half.y, 2, size.y), BAR_COLOR)
		canvas.draw_rect(Rect2(-half.x + x + 1, -half.y, 1, size.y), BAR_COLOR.lightened(0.25))
	canvas.draw_rect(Rect2(-half.x, -half.y + 3, size.x, 2), BAR_COLOR.darkened(0.2))
	canvas.draw_rect(Rect2(-half.x, half.y - 5, size.x, 2), BAR_COLOR.darkened(0.2))

func _set_barriers(closed: bool) -> void:
	for body in _barriers:
		var shape := body.get_child(0) as CollisionShape2D
		shape.set_deferred("disabled", not closed)
		body.get_node("Bars").visible = closed
		body.get_node("Glow").enabled = closed

#------------------------------------------------------------------------------|
## Dotted line of faint runes marking the edge of the safe zone.
func _make_rune_line() -> Node2D:
	var line := Node2D.new()
	line.name = "RuneLine"
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	line.material = unshaded
	var from: Vector2
	var to: Vector2
	match entry_dir:
		Vector2i.LEFT:
			from = Vector2(safe_rect.end.x, safe_rect.position.y)
			to = safe_rect.end
		Vector2i.RIGHT:
			from = safe_rect.position
			to = Vector2(safe_rect.position.x, safe_rect.end.y)
		Vector2i.UP:
			from = Vector2(safe_rect.position.x, safe_rect.end.y)
			to = safe_rect.end
		_:
			from = safe_rect.position
			to = Vector2(safe_rect.end.x, safe_rect.position.y)
	line.draw.connect(func(): _draw_runes(line, from, to))

	var glow := PointLight2D.new()
	glow.texture = LIGHT_TEXTURE
	glow.texture_scale = 0.35
	glow.color = RUNE_COLOR
	glow.energy = 0.35
	glow.position = (from + to) * 0.5
	line.add_child(glow)
	return line

func _draw_runes(canvas: Node2D, from: Vector2, to: Vector2) -> void:
	var length := from.distance_to(to)
	var dir := (to - from).normalized()
	var steps := int(length / 6.0)
	for i in steps:
		var flicker := 0.45 + 0.35 * sin(_time * 3.0 + i * 0.9)
		var color := RUNE_COLOR
		color.a = flicker
		var at := (from + dir * (i * 6.0 + 3.0)).floor()
		canvas.draw_rect(Rect2(at - Vector2.ONE, Vector2(2, 2)), color)

func _process(delta: float) -> void:
	_time += delta
	if _rune_line.visible:
		_rune_line.queue_redraw()
	if sealed:
		for body in _barriers:
			body.get_node("Bars").queue_redraw()

#------------------------------------------------------------------------------|
func _play_sfx(pitch: float) -> void:
	var sfx := AudioStreamPlayer2D.new()
	sfx.stream = SEAL_SFX
	sfx.pitch_scale = pitch
	add_child(sfx)
	sfx.global_position = room_rect.get_center()
	sfx.max_distance = 2000.0
	sfx.play()
	sfx.finished.connect(sfx.queue_free)

func _show_boss_ui() -> void:
	if not is_instance_valid(boss):
		return
	var level := get_tree().get_first_node_in_group("level")
	var ui: Node = level.get_node_or_null("UI") if level else null
	if not ui:
		return
	_ui = BossHealthUI.create(boss)
	ui.add_child(_ui)
