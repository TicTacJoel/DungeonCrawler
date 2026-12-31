class_name DeliveryProjectile
extends SpellDelivery

@export var projectile_scene: PackedScene = preload("res://Scenes/Attacks/projectile.tscn")
@export var speed: float = 200.0
## By default a projectile stops (and resolves) on the first wall it hits.
## Enable for spells that are meant to fly through the environment.
@export var passes_through_walls: bool = false
## Seconds before the projectile fizzles; range = speed * lifetime.
@export var lifetime: float = 3.0

const ENVIRONMENT_LAYER := 1

func execute(caster: Node2D, spell: SpellData, origin: Vector2, target_point: Vector2) -> void:
	var projectile = projectile_scene.instantiate()
	# Launch from the center of the caster's own collider: physics keeps that
	# collider out of walls, so a projectile (smaller than it) starting there
	# can't overlap the wall the caster stands against. The feet or the
	# sprite center can.
	projectile.global_position = origin + _launch_offset(caster)
	projectile.target = target_point
	projectile.speed = speed
	var timer := projectile.get_node_or_null("Timer") as Timer
	if timer:
		timer.wait_time = lifetime
	projectile.caster = caster
	projectile.spell = spell
	projectile.set_collision_mask_value(ENVIRONMENT_LAYER, not passes_through_walls)
	SpellDelivery.world_of(caster).add_child(projectile)

#------------------------------------------------------------------------------|
static func _launch_offset(caster: Node2D) -> Vector2:
	var collider := caster.get_node_or_null("CollisionShape2D") as Node2D
	return collider.global_position - caster.global_position if collider else Vector2.ZERO
