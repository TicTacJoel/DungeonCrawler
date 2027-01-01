extends CharacterBody2D
class_name Enemy

## Optional re-usable stat block. When set, health/damage/speed/experience
## below are overwritten in _ready() with monster_data's stats scaled for
## `level`, so a single MonsterData resource can back any number of enemy
## scenes/instances. Leaving it empty keeps the old per-scene @export stats
## (e.g. GoblinSpear, which hasn't been switched over yet).
##
## Networking: the server is authoritative. Every peer instances the same
## enemy at the same node path (DungeonGenerator), but only the server runs
## AI, movement, damage and death. It replicates `sync_position`, `health`
## and the sprite flip via the MultiplayerSynchronizer; clients just
## interpolate. Attacks and deaths are RPC'd so every peer sees them.
@export var monster_data: MonsterData
@export var level: int = 1

@export var movement_speed: float = 100.0
@export var acceleration: float = 5
@export var health: int = 10
@export var experience: int = 1
@export var damage = 2

@onready var sprite: Sprite2D = $Sprite2D
@onready var collision_shape: CollisionShape2D = $CollisionShape2D

signal remove_from_array(object)
signal died(enemy: Node)

var target: Node2D
var target_list: Array = []
var _target_memory: float = 0.0
var _attack_cooldown: float = 0.0
## Scales this enemy's spell damage by its level (see MonsterData).
var damage_multiplier: float = 1.0
var max_health: int = 10
var is_dead: bool = false
## Server → clients position; clients interpolate toward it.
var sync_position: Vector2 = Vector2.INF

#------------------------------------------------------------------------------|
func _ready() -> void:
	_apply_monster_data()
	add_child(preload("res://Scripts/Actors/actor_health_bar.gd").new()) # only visible while hurt
	_add_light()

## Small dim glow so enemies are visible in the dark (no shadows: cheap).
func _add_light() -> void:
	var light := PointLight2D.new()
	light.name = "Glow"
	light.texture = preload("res://Assets/Sprites/Light/light.png")
	light.texture_scale = 0.2
	light.energy = 0.45
	light.color = Color(1.0, 0.55, 0.4)
	light.position = Vector2(0, -8)
	add_child(light)

#------------------------------------------------------------------------------|
func _apply_monster_data() -> void:
	if not monster_data:
		max_health = health
		return
	health = int(round(monster_data.get_health(level)))
	max_health = health
	damage = int(round(monster_data.get_damage(level)))
	movement_speed = monster_data.get_movement_speed(level)
	experience = monster_data.get_experience(level)
	damage_multiplier = monster_data.get_damage_multiplier(level)
	MonsterData.apply_detection_radius(self, monster_data.detection_radius)

#------------------------------------------------------------------------------|
func _physics_process(delta: float) -> void:
	if is_dead:
		return

	if not multiplayer.is_server():
		global_position = HelperFunctions.ClientInterpolate(global_position, sync_position, delta)
		return

	server_process(delta)
	sync_position = global_position

#------------------------------------------------------------------------------|
## Server-only AI tick. Subclasses override this instead of _physics_process.
func server_process(delta: float) -> void:
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	refresh_target(delta)
	chase_target()
	try_attack()
	animate_enemy()
	move_and_slide()

#------------------------------------------------------------------------------|
## Server: chase a detected player this enemy can actually see (no wall in
## between, not stealthed). Hidden players stay in target_list so they're
## picked up again once visible. See Perception.
func refresh_target(delta: float) -> void:
	var picked := Perception.pick_target(self, target_list, target, _target_memory, delta)
	target = picked[0]
	_target_memory = picked[1]
	if not target:
		velocity = velocity.move_toward(Vector2.ZERO, acceleration)

#------------------------------------------------------------------------------|
## Melee: walk up to the target and stop once it's in attack range.
func chase_target() -> void:
	if not target:
		return
	var direction_normal: Vector2 = (target.global_position - global_position).normalized()
	if distance_to_target() > get_attack_range() * 0.8:
		velocity = velocity.move_toward(direction_normal * get_speed(), acceleration)
	else:
		velocity = velocity.move_toward(Vector2.ZERO, acceleration)

#------------------------------------------------------------------------------|
## Server: cast monster_data.spells[0] at the target when it is in range,
## in sight and the attack is off cooldown. Melee and ranged enemies share
## this; only the spell (a stab vs. a projectile) differs.
func try_attack() -> void:
	var spell := get_attack_spell()
	if not target or not spell or _attack_cooldown > 0.0:
		return
	if distance_to_target() > get_attack_range() or not Perception.can_see(self, target):
		return
	_attack_cooldown = spell.cooldown
	rpc_cast_spell.rpc(0, global_position, Hurtbox.center_of(target))

#------------------------------------------------------------------------------|
func get_attack_spell() -> SpellData:
	if monster_data and monster_data.spells.size() > 0:
		return monster_data.spells[0]
	return null

func get_attack_range() -> float:
	return monster_data.attack_range if monster_data else 20.0

## Current movement speed, including slows (StatusChill).
func get_speed() -> float:
	return movement_speed * StatusHolder.speed_multiplier(self)

## From this enemy's body to the nearest part of the target's body.
func distance_to_target() -> float:
	var center := Hurtbox.center_of(self)
	return center.distance_to(Hurtbox.closest_point_on(target, center))

#------------------------------------------------------------------------------|
## Face the target while there is one (so attacks never come out of the
## enemy's back, e.g. a caster backing away), otherwise the walk direction.
## The art faces left; flip_h faces right.
func animate_enemy() -> void:
	if target:
		var dx := target.global_position.x - global_position.x
		if absf(dx) > 1.0:
			sprite.flip_h = dx > 0.0
		return

	var normal_velocity: Vector2 = velocity.normalized()

	if normal_velocity.x > 0.1:
		sprite.flip_h = true
		#animation_player.play("walk")
	elif normal_velocity.x < -0.1:
		sprite.flip_h = false
		#animation_player.play("walk")
	#else:
		#animation_player.stop()

#------------------------------------------------------------------------------|
func _on_player_detect_area_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		target_list.append(body)
		if not target_list.is_empty():
			target = target_list.front()

#------------------------------------------------------------------------------|
func _on_player_detect_area_body_exited(body: Node2D) -> void:
	if body.is_in_group("player"):
		if target_list.has(body):
			target_list.erase(body)

		if target_list.is_empty():
			target = null
			velocity = Vector2.ZERO
		else:
			target = target_list.front()

#------------------------------------------------------------------------------|
## Spell hits resolve on every peer (player casts are RPC'd call_local), so
## only the server's copy of the hit counts.
func take_damage(amount: int) -> void:
	if is_dead or not multiplayer.is_server():
		return

	health -= amount
	if health <= 0:
		rpc_die.rpc()
		return
	rpc_hit_flash.rpc()

#------------------------------------------------------------------------------|
@rpc("authority", "call_local", "unreliable")
func rpc_hit_flash() -> void:
	#play_damage_sfx()
	# Only the sprite: the health bar (a child) must not flash with it.
	sprite.modulate = Color(10, 0, 0)

	await get_tree().create_timer(0.2).timeout

	if is_instance_valid(self):
		sprite.modulate = Color(1, 1, 1)

#------------------------------------------------------------------------------|
## Server decides to attack; every peer spawns the same projectile/effect.
## Damage to players is then applied by each player's own peer.
@rpc("authority", "call_local", "reliable")
func rpc_cast_spell(spell_index: int, origin: Vector2, target_point: Vector2) -> void:
	if not monster_data or spell_index >= monster_data.spells.size():
		return
	var spell: SpellData = monster_data.spells[spell_index]
	if spell.cosmetics:
		spell.cosmetics.play_cast(self, target_point - origin)
	spell.delivery.execute(self, spell, origin, target_point)

#------------------------------------------------------------------------------|
#func play_damage_sfx() -> void:
	#damage_sfx.play()

#------------------------------------------------------------------------------|
@rpc("authority", "call_local", "reliable")
func rpc_die() -> void:
	die()

#------------------------------------------------------------------------------|
func die() -> void:
	if is_dead:
		return
	is_dead = true
	health = 0
	died.emit(self)

	sprite.visible = false
	var glow := get_node_or_null("Glow") as PointLight2D
	if glow:
		glow.enabled = false
	collision_shape.set_deferred("disabled", true)
	# The node lingers for a second: make sure nothing ticks on it or hits it.
	StatusHolder.clear(self)
	remove_from_group("enemy")
	var hurtbox := Hurtbox.of(self)
	if hurtbox:
		hurtbox.set_deferred("monitorable", false)

	await get_tree().create_timer(1).timeout

	queue_free()
