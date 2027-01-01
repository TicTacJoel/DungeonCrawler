extends CharacterBody2D
class_name Boss

## Shared boss body; `definition` (BossDefinition) makes it a specific boss:
## sprite, animation, body size, stats, attacks and phases.
##
## Lifecycle: DORMANT until its BossArena starts the fight (activate()),
## then chase -> telegraph -> attack -> recover. Below the definition's
## phase_two_threshold it enrages (phase 2): faster, shorter cooldowns and
## phase 2 attacks unlock. Attack patterns: see BossAttackData.
##
## Networking (same model as Enemy): the server runs the state machine and
## owns `health`; the synchronizer replicates `sync_position`, `health` and
## the sprite flip. Telegraphs, attacks, hazards, summons and the phase
## change are RPC'd with every aim point already decided, so every peer
## draws and resolves the same thing; each player's own peer then decides
## whether it was hit.

enum BossState {
	DORMANT,
	IDLE,
	CHASE,
	TELEGRAPH,
	ATTACKING,
	CHARGING,
	RECOVER,
	DEAD,
}

const AIM_DISTANCE := 400.0 # projectile patterns aim this far out
const SUMMON_DELAY := 1.0
const ROAR_SFX := preload("res://Assets/Audio/SFX/Spells/impact_slam.wav")

@export var definition: BossDefinition
@export var monster_data: MonsterData
@export var level: int = 1
@export var attacks: Array[BossAttackData] = []
@export var acceleration: float = 8.0

## The boss never leaves this world rect (set by the generator). Empty = anywhere.
var arena_rect: Rect2 = Rect2()

@onready var sprite: Sprite2D = $Sprite2D
@onready var collision_shape: CollisionShape2D = $CollisionShape2D

signal died(boss: Node)
signal health_changed(current: float, maximum: float)
## Server: hit while still dormant; the BossArena starts the fight.
signal provoked

var display_name: String = "Boss"
var health: float = 100.0:
	set(value):
		health = value
		# Runs on clients too when the synchronizer updates it.
		health_changed.emit(health, max_health)
var max_health: float = 100.0
var damage: float = 10.0
var movement_speed: float = 80.0

var target: Node2D
var _target_memory: float = 0.0
## Scales the boss' spell damage by its level (see MonsterData).
var damage_multiplier: float = 1.0
var target_list: Array = []

var state: BossState = BossState.DORMANT
var phase: int = 1
var _state_timer: float = 0.0
var _global_attack_cooldown: float = 0.0
var _side_attack_cooldown: float = 0.0 # hazards / summons
var _rng := RandomNumberGenerator.new()

# Current attack. Aim is locked when the telegraph starts, so moving out of
# the drawn area during the wind-up dodges it.
var _pending_attack: BossAttackData
var _attack_origin: Vector2
var _aims: PackedVector2Array = PackedVector2Array()
var _telegraphs: Array[ShapeTelegraph] = []
var _telegraph_total: float = 0.0
var _combo_attack: BossAttackData
var _combo_left: int = 0
var _charge_velocity: Vector2 = Vector2.ZERO

# Server: attacks queued by health thresholds; used thresholds.
var _queued_attacks: Array[int] = []
var _used_triggers: Dictionary = {}
var _summon_counter: int = 0
var _summons: Array[Node] = []

# Animation (every peer, local).
var _anim_time: float = 0.0
var _attack_anim: float = -1.0
var _last_position: Vector2 = Vector2.INF
var _strafe_sign: float = 1.0
var _strafe_timer: float = 0.0

## Server → clients position; clients interpolate toward it.
var sync_position: Vector2 = Vector2.INF

#------------------------------------------------------------------------------|
func _ready() -> void:
	_rng.randomize()
	_apply_definition()
	_apply_monster_data()
	var glow := PointLight2D.new()
	glow.name = "Glow"
	glow.texture = preload("res://Assets/Sprites/Light/light.png")
	glow.texture_scale = 0.4
	glow.energy = 0.55
	glow.color = Color(1.0, 0.5, 0.35)
	glow.position = Vector2(0, -20)
	add_child(glow)
	var old_bar := get_node_or_null("HealthBar")
	if old_bar:
		old_bar.visible = false # BossHealthUI shows the bar during the fight

#------------------------------------------------------------------------------|
func _apply_definition() -> void:
	if not definition:
		return
	display_name = definition.display_name
	if definition.monster_data:
		monster_data = definition.monster_data
	if not definition.attacks.is_empty():
		attacks = definition.attacks
	if definition.texture:
		sprite.texture = definition.texture
		sprite.hframes = maxi(definition.hframes, 1)
		sprite.vframes = maxi(definition.vframes, 1)
		sprite.frame = definition.idle_frames.x
		sprite.position = definition.sprite_offset
		sprite.scale = Vector2.ONE * definition.sprite_scale
		sprite.modulate = definition.tint

	var body := CapsuleShape2D.new()
	body.radius = definition.body_radius
	body.height = maxf(definition.body_height, definition.body_radius * 2.0)
	collision_shape.shape = body
	collision_shape.position = Vector2(0, -definition.body_radius * 0.6)

	var hurtbox := Hurtbox.of(self)
	if hurtbox:
		var hurt_shape := hurtbox.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if hurt_shape:
			var rect := RectangleShape2D.new()
			rect.size = definition.hurtbox_size
			hurt_shape.shape = rect
			hurt_shape.position = definition.hurtbox_offset

#------------------------------------------------------------------------------|
func _apply_monster_data() -> void:
	if not monster_data:
		max_health = health
		return
	max_health = monster_data.get_health(level)
	health = max_health
	damage = monster_data.get_damage(level)
	movement_speed = monster_data.get_movement_speed(level)
	damage_multiplier = monster_data.get_damage_multiplier(level)
	MonsterData.apply_detection_radius(self, monster_data.detection_radius)
	if display_name == "Boss" and monster_data.monster_name != "":
		display_name = monster_data.monster_name

#------------------------------------------------------------------------------|
## Called on every peer by the BossArena when the fight starts.
func activate() -> void:
	if state == BossState.DORMANT:
		state = BossState.IDLE
		_global_attack_cooldown = 1.0

func is_active() -> bool:
	return state != BossState.DORMANT and state != BossState.DEAD

#------------------------------------------------------------------------------|
func _physics_process(delta: float) -> void:
	if state == BossState.DEAD:
		return
	_animate(delta)

	if not multiplayer.is_server():
		global_position = HelperFunctions.ClientInterpolate(global_position, sync_position, delta)
		_update_telegraph(delta)
		return

	if state == BossState.DORMANT:
		velocity = Vector2.ZERO
		sync_position = global_position
		return

	_global_attack_cooldown = maxf(0.0, _global_attack_cooldown - delta)
	_side_attack_cooldown = maxf(0.0, _side_attack_cooldown - delta)
	# Only players inside the arena, in line of sight and not stealthed.
	var picked := Perception.pick_target(self, _arena_candidates(), target, _target_memory, delta)
	target = picked[0]
	_target_memory = picked[1]

	match state:
		BossState.IDLE:
			velocity = velocity.move_toward(Vector2.ZERO, acceleration)
			if target:
				state = BossState.CHASE
		BossState.CHASE:
			_process_chase(delta)
		BossState.TELEGRAPH:
			velocity = Vector2.ZERO
			_update_telegraph(delta)
			if _state_timer <= 0.0:
				rpc_execute_attack.rpc()
		BossState.ATTACKING:
			velocity = velocity.move_toward(Vector2.ZERO, acceleration)
			_state_timer -= delta
			if _state_timer <= 0.0:
				_after_attack()
		BossState.CHARGING:
			velocity = _charge_velocity
			_state_timer -= delta
			if _state_timer <= 0.0 or get_slide_collision_count() > 0:
				velocity = Vector2.ZERO
				state = BossState.RECOVER
				_state_timer = _recover_time() * 1.6 # a charge leaves it open
		BossState.RECOVER:
			velocity = velocity.move_toward(Vector2.ZERO, acceleration)
			_state_timer -= delta
			if _state_timer <= 0.0:
				state = BossState.CHASE if target else BossState.IDLE

	move_and_slide()
	if arena_rect.has_area():
		global_position = global_position.clamp(arena_rect.position, arena_rect.end)
	sync_position = global_position

func _arena_candidates() -> Array:
	if not arena_rect.has_area():
		return target_list
	var area := arena_rect.grow(24.0)
	return target_list.filter(func(p): return is_instance_valid(p) and area.has_point(p.global_position))

func _speed() -> float:
	var speed := movement_speed * StatusHolder.speed_multiplier(self)
	if phase >= 2 and definition:
		speed *= definition.phase_two_speed
	return speed

func _recover_time() -> float:
	return definition.recover_time if definition else 0.5

func _cooldown_scale() -> float:
	return definition.phase_two_cooldown if phase >= 2 and definition else 1.0

#------------------------------------------------------------------------------|
func _process_chase(delta: float) -> void:
	if not target:
		state = BossState.IDLE
		return

	var to_target: Vector2 = target.global_position - global_position
	var distance: float = to_target.length()
	var dir := to_target.normalized()
	var keep: float = definition.keep_distance if definition else 0.0
	var desired := dir * _speed()
	if keep > 0.0:
		# Ranged: back off when close, close in when far, strafe in between.
		_strafe_timer -= delta
		if _strafe_timer <= 0.0:
			_strafe_timer = _rng.randf_range(1.5, 3.0)
			_strafe_sign = -_strafe_sign
		if distance < keep:
			desired = -dir * _speed()
		elif distance < keep * 1.8:
			desired = dir.orthogonal() * _strafe_sign * _speed() * 0.6
	elif distance < 24.0:
		desired = Vector2.ZERO
	velocity = velocity.move_toward(desired, acceleration)
	sprite.flip_h = to_target.x > 0.0

	# Health-triggered attacks (summons) go first.
	if not _queued_attacks.is_empty():
		_start_attack(attacks[_queued_attacks.pop_front()])
		return

	var attack := _pick_attack(distance)
	if attack:
		_start_attack(attack)

#------------------------------------------------------------------------------|
func _pick_attack(distance: float) -> BossAttackData:
	var usable: Array[BossAttackData] = []
	var total := 0.0
	for attack in attacks:
		if _is_usable(attack, distance):
			usable.append(attack)
			total += maxf(attack.weight, 0.01)
	if usable.is_empty():
		return null
	var roll := _rng.randf() * total
	for attack in usable:
		roll -= maxf(attack.weight, 0.01)
		if roll <= 0.0:
			return attack
	return usable.back()

func _is_usable(attack: BossAttackData, distance: float) -> bool:
	if level < attack.min_level or phase < attack.min_phase or not attack.trigger_at_health.is_empty():
		return false
	if not attack.locks_boss():
		if _side_attack_cooldown > 0.0:
			return false
		if attack.pattern == BossAttackData.Pattern.SUMMON:
			return not attack.summon_scenes.is_empty()
		return attack.spell != null
	if _global_attack_cooldown > 0.0 or not attack.spell:
		return false
	match attack.pattern:
		BossAttackData.Pattern.RING:
			return distance <= 280.0
		BossAttackData.Pattern.CHARGE:
			return distance >= 56.0 and distance <= _charge_length(attack) + 40.0
	if attack.is_self_centered:
		return distance <= _self_reach(attack.spell)
	return distance <= attack.spell.cast_range

func _charge_length(attack: BossAttackData) -> float:
	var line: ShapeLine = (attack.spell.shape as ShapeLine) if attack.spell else null
	return line.length if line else 160.0

func _self_reach(spell: SpellData) -> float:
	var circle := spell.shape as ShapeCircle
	return circle.radius * 0.85 if circle else 60.0

#------------------------------------------------------------------------------|
## Server: decides every aim point, then tells every peer.
func _start_attack(attack: BossAttackData, telegraph_override: float = -1.0) -> void:
	var index := attacks.find(attack)
	if index < 0:
		return
	var telegraph := attack.telegraph_time if telegraph_override < 0.0 else telegraph_override
	if phase >= 2:
		telegraph *= 0.85

	match attack.pattern:
		BossAttackData.Pattern.HAZARD:
			_side_attack_cooldown = attack.cooldown * _cooldown_scale()
			rpc_spawn_hazard.rpc(index, _hazard_points(attack), telegraph)
			return
		BossAttackData.Pattern.SUMMON:
			_side_attack_cooldown = attack.cooldown * _cooldown_scale()
			_summon(index, attack)
			return

	if attack.pattern == BossAttackData.Pattern.COMBO and telegraph_override < 0.0:
		_combo_attack = attack
		_combo_left = maxi(attack.count - 1, 0)
	elif telegraph_override < 0.0:
		_combo_attack = null
		_combo_left = 0
	_global_attack_cooldown = attack.cooldown * _cooldown_scale()
	rpc_begin_attack.rpc(index, global_position, _compute_aims(attack), telegraph)

func _compute_aims(attack: BossAttackData) -> PackedVector2Array:
	var aims := PackedVector2Array()
	var origin := global_position
	var target_point: Vector2 = target.global_position if target else origin + Vector2.DOWN * 64.0
	var to_target := target_point - origin
	if to_target.is_zero_approx():
		to_target = Vector2.DOWN
	match attack.pattern:
		BossAttackData.Pattern.RING:
			var count := maxi(attack.count, 1)
			var offset := _rng.randf() * TAU
			for i in count:
				aims.append(origin + Vector2.RIGHT.rotated(offset + TAU * i / count) * AIM_DISTANCE)
		BossAttackData.Pattern.VOLLEY:
			var count := maxi(attack.count, 1)
			var spread := deg_to_rad(attack.spread_degrees)
			for i in count:
				var t := 0.0 if count == 1 else float(i) / (count - 1) - 0.5
				aims.append(origin + to_target.normalized().rotated(t * spread) * AIM_DISTANCE)
		BossAttackData.Pattern.CHARGE:
			var end := origin + to_target.normalized() * _charge_length(attack)
			if arena_rect.has_area():
				end = end.clamp(arena_rect.position, arena_rect.end)
			aims.append(end)
		_:
			aims.append(origin if attack.is_self_centered else target_point)
	return aims

func _hazard_points(attack: BossAttackData) -> PackedVector2Array:
	var points := PackedVector2Array()
	var players := _arena_candidates().filter(func(p): return Perception.is_targetable(p))
	for i in maxi(attack.count, 1):
		var center: Vector2
		if not players.is_empty() and i % 3 != 2:
			center = players[i % players.size()].global_position
		elif arena_rect.has_area():
			center = Vector2(_rng.randf_range(arena_rect.position.x, arena_rect.end.x),
				_rng.randf_range(arena_rect.position.y, arena_rect.end.y))
		else:
			center = global_position
		var point := center + Vector2.RIGHT.rotated(_rng.randf() * TAU) * _rng.randf_range(0.0, attack.hazard_radius)
		if arena_rect.has_area():
			point = point.clamp(arena_rect.position, arena_rect.end)
		points.append(point)
	return points

func _after_attack() -> void:
	if _combo_left > 0 and _combo_attack and target:
		_combo_left -= 1
		_start_attack(_combo_attack, _combo_attack.telegraph_time * 0.55)
		return
	_combo_attack = null
	state = BossState.RECOVER
	_state_timer = _recover_time()

#------------------------------------------------------------------------------|
@rpc("authority", "call_local", "reliable")
func rpc_begin_attack(attack_index: int, origin: Vector2, aims: PackedVector2Array, telegraph_time: float) -> void:
	if attack_index < 0 or attack_index >= attacks.size():
		return
	var attack := attacks[attack_index]
	_pending_attack = attack
	_attack_origin = origin
	_aims = aims
	state = BossState.TELEGRAPH
	_state_timer = telegraph_time
	_telegraph_total = telegraph_time
	velocity = Vector2.ZERO

	_clear_telegraphs()
	for aim in aims:
		var telegraph := _make_telegraph(attack, origin, aim)
		if telegraph:
			add_child(telegraph)
			_telegraphs.append(telegraph)
	modulate = Color(1.6, 1.2, 1.2)

func _make_telegraph(attack: BossAttackData, origin: Vector2, aim: Vector2) -> ShapeTelegraph:
	var spell := attack.spell
	if not spell:
		return null
	var forward := aim - origin
	if attack.pattern == BossAttackData.Pattern.RING or attack.pattern == BossAttackData.Pattern.VOLLEY \
			or spell.delivery is DeliveryProjectile:
		# Projectiles: short arrows showing where each shot will fly.
		var arrow := ShapeLine.new()
		arrow.length = 44.0
		arrow.width = 6.0
		return ShapeTelegraph.create(arrow, origin + DeliveryProjectile._launch_offset(self), forward)
	if not spell.shape:
		return null
	# Mirror DeliveryInstant: anchored shapes (cone/line) sit on the boss,
	# the rest on the aimed point.
	var at := origin if spell.shape.is_caster_anchored() else aim
	return ShapeTelegraph.create(spell.shape, at, forward)

func _update_telegraph(delta: float) -> void:
	if state != BossState.TELEGRAPH:
		return
	_state_timer -= delta
	var progress := 1.0 - _state_timer / maxf(_telegraph_total, 0.01)
	for telegraph in _telegraphs:
		if is_instance_valid(telegraph):
			telegraph.progress = progress

#------------------------------------------------------------------------------|
@rpc("authority", "call_local", "reliable")
func rpc_execute_attack() -> void:
	_clear_telegraphs()
	modulate = Color.WHITE
	_attack_anim = 0.0

	var attack := _pending_attack
	_pending_attack = null
	state = BossState.ATTACKING
	_state_timer = 0.25

	if not attack or not attack.spell or _aims.is_empty():
		return

	var first_aim := _aims[0]
	if attack.spell.cosmetics:
		attack.spell.cosmetics.play_cast(self, first_aim - _attack_origin)
	for aim in _aims:
		attack.spell.delivery.execute(self, attack.spell, _attack_origin, aim)

	if attack.pattern == BossAttackData.Pattern.CHARGE and multiplayer.is_server():
		var path := first_aim - _attack_origin
		state = BossState.CHARGING
		_charge_velocity = path.normalized() * attack.charge_speed
		_state_timer = path.length() / maxf(attack.charge_speed, 1.0)
		sprite.flip_h = path.x > 0.0

func _clear_telegraphs() -> void:
	for telegraph in _telegraphs:
		if is_instance_valid(telegraph):
			telegraph.queue_free()
	_telegraphs.clear()

#------------------------------------------------------------------------------|
## Every peer: telegraphed impacts that resolve on their own (the boss keeps
## moving). Damage to players counts on each player's own peer as usual.
@rpc("authority", "call_local", "reliable")
func rpc_spawn_hazard(attack_index: int, points: PackedVector2Array, telegraph_time: float) -> void:
	if attack_index < 0 or attack_index >= attacks.size():
		return
	var attack := attacks[attack_index]
	if attack.spell and attack.spell.cosmetics:
		attack.spell.cosmetics.play_cast(self, Vector2.DOWN)
	_attack_anim = 0.0
	SpellDelivery.world_of(self).add_child(BossHazard.create(self, attack.spell, points, telegraph_time))

#------------------------------------------------------------------------------|
## Server: pick spots, show summoning circles everywhere, then spawn.
func _summon(attack_index: int, attack: BossAttackData) -> void:
	var points := PackedVector2Array()
	var scene_indices := PackedInt32Array()
	for i in maxi(attack.count, 1):
		var point := global_position + Vector2.RIGHT.rotated(_rng.randf() * TAU) * _rng.randf_range(40.0, 90.0)
		if arena_rect.has_area():
			point = point.clamp(arena_rect.position + Vector2(16, 16), arena_rect.end - Vector2(16, 16))
		points.append(point)
		scene_indices.append(_rng.randi_range(0, attack.summon_scenes.size() - 1))
	rpc_summon_circles.rpc(points)
	await get_tree().create_timer(SUMMON_DELAY).timeout
	if not is_instance_valid(self) or state == BossState.DEAD:
		return
	rpc_spawn_summons.rpc(attack_index, points, scene_indices, _summon_counter)
	_summon_counter += points.size()

@rpc("authority", "call_local", "reliable")
func rpc_summon_circles(points: PackedVector2Array) -> void:
	_attack_anim = 0.0
	var circle := ShapeCircle.new()
	circle.radius = 12.0
	var visual: Node2D = BossHazard.create(self, null, points, SUMMON_DELAY, circle, Color(0.7, 0.3, 1.0))
	SpellDelivery.world_of(self).add_child(visual)

@rpc("authority", "call_local", "reliable")
func rpc_spawn_summons(attack_index: int, points: PackedVector2Array, scene_indices: PackedInt32Array, first_id: int) -> void:
	if attack_index < 0 or attack_index >= attacks.size():
		return
	var attack := attacks[attack_index]
	for i in points.size():
		var scene_index := scene_indices[i] if i < scene_indices.size() else 0
		if scene_index < 0 or scene_index >= attack.summon_scenes.size():
			continue
		var enemy := attack.summon_scenes[scene_index].instantiate()
		# Same name on every peer so the server's copy drives the clients'.
		enemy.name = "Summon_%d" % (first_id + i)
		if "level" in enemy:
			enemy.level = level
		get_parent().add_child(enemy)
		enemy.global_position = points[i]
		_summons.append(enemy)

#------------------------------------------------------------------------------|
@rpc("authority", "call_local", "reliable")
func rpc_enter_phase(new_phase: int) -> void:
	phase = new_phase
	if definition:
		sprite.modulate = definition.tint * definition.phase_two_tint
	var roar := AudioStreamPlayer2D.new()
	roar.stream = ROAR_SFX
	roar.pitch_scale = 0.55
	add_child(roar)
	roar.play()
	roar.finished.connect(roar.queue_free)
	for player in get_tree().get_nodes_in_group("player"):
		if player.has_method("camera_shake"):
			player.camera_shake(4.0, 0.6)
	_show_floating_text("ENRAGED")

func _show_floating_text(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 10)
	label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 3)
	label.position = Vector2(-24, -80)
	label.z_index = 30
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	label.material = unshaded
	add_child(label)
	var tween := label.create_tween()
	tween.tween_property(label, "position:y", -100.0, 1.2)
	tween.parallel().tween_property(label, "modulate:a", 0.0, 1.2)
	tween.tween_callback(label.queue_free)

#------------------------------------------------------------------------------|
## Sprite sheet animation, run locally on every peer.
func _animate(delta: float) -> void:
	if not definition or sprite.hframes * sprite.vframes <= 1:
		_last_position = global_position
		return
	_anim_time += delta
	var fps: float = maxf(definition.anim_fps, 1.0)
	var attack_range: Vector2i = definition.attack_frames
	if state == BossState.TELEGRAPH:
		sprite.frame = attack_range.x # wind-up pose
	elif _attack_anim >= 0.0:
		_attack_anim += delta
		var frame: int = attack_range.x + 1 + int(_attack_anim * fps)
		if frame <= attack_range.y:
			sprite.frame = frame
		else:
			_attack_anim = -1.0
	if state != BossState.TELEGRAPH and _attack_anim < 0.0:
		var moved := 0.0 if _last_position == Vector2.INF else global_position.distance_to(_last_position)
		var frames: Vector2i = definition.walk_frames if moved > 0.15 or state == BossState.CHARGING else definition.idle_frames
		var count: int = frames.y - frames.x + 1
		sprite.frame = frames.x + int(_anim_time * fps) % maxi(count, 1)
	_last_position = global_position

#------------------------------------------------------------------------------|
func _on_player_detect_area_body_entered(body: Node2D) -> void:
	if body.is_in_group("player") and not target_list.has(body):
		target_list.append(body)

#------------------------------------------------------------------------------|
func _on_player_detect_area_body_exited(body: Node2D) -> void:
	if body.is_in_group("player"):
		target_list.erase(body)
		if target == body:
			target = null

#------------------------------------------------------------------------------|
## Spell hits resolve on every peer; only the server's copy counts.
func take_damage(amount: int) -> void:
	if state == BossState.DEAD or not multiplayer.is_server():
		return
	if state == BossState.DORMANT:
		provoked.emit()

	health = maxf(0.0, health - amount)

	if health <= 0:
		rpc_die.rpc()
		return
	rpc_hit_flash.rpc()
	_check_health_triggers()

func _check_health_triggers() -> void:
	var fraction := health / maxf(max_health, 1.0)
	if phase == 1 and definition and definition.phase_two_threshold > 0.0 \
			and fraction <= definition.phase_two_threshold:
		rpc_enter_phase.rpc(2)
	for i in attacks.size():
		var attack := attacks[i]
		if level < attack.min_level:
			continue
		for threshold in attack.trigger_at_health:
			var key := "%d:%s" % [i, threshold]
			if fraction <= threshold and not _used_triggers.has(key):
				_used_triggers[key] = true
				_queued_attacks.append(i)

#------------------------------------------------------------------------------|
@rpc("authority", "call_local", "unreliable")
func rpc_hit_flash() -> void:
	modulate = Color(10, 0, 0)
	await get_tree().create_timer(0.15).timeout
	if is_instance_valid(self) and state != BossState.DEAD:
		modulate = Color(1.6, 1.2, 1.2) if state == BossState.TELEGRAPH else Color.WHITE

#------------------------------------------------------------------------------|
@rpc("authority", "call_local", "reliable")
func rpc_die() -> void:
	die()

#------------------------------------------------------------------------------|
func die() -> void:
	if state == BossState.DEAD:
		return
	state = BossState.DEAD
	health = 0.0
	_clear_telegraphs()
	died.emit(self)
	if multiplayer.is_server():
		EventBus.spawn_loot_box.emit(global_position, 3)
		# Adds die with their master.
		for summon in _summons:
			if is_instance_valid(summon) and summon.has_method("rpc_die") and not summon.get("is_dead"):
				summon.rpc_die.rpc()

	sprite.visible = false
	var glow := get_node_or_null("Glow") as PointLight2D
	if glow:
		glow.enabled = false
	collision_shape.set_deferred("disabled", true)
	StatusHolder.clear(self)
	remove_from_group("enemy")
	var hurtbox := Hurtbox.of(self)
	if hurtbox:
		hurtbox.set_deferred("monitorable", false)

	await get_tree().create_timer(1.5).timeout

	queue_free()
