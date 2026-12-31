extends "res://Scenes/Actors/enemies/regular/enemy.gd"
class_name RangedCasterEnemy

## Keeps its distance and casts monster_data.spells[0] at the target instead
## of chasing into melee range. Re-uses the player spell pipeline directly —
## no bespoke "enemy projectile" code, just a SpellData resource whose shape
## targets the "player" group.

## Movement only; attacking is Enemy.try_attack() with spells[0].
func chase_target() -> void:
	if not target:
		velocity = velocity.move_toward(Vector2.ZERO, acceleration)
		return

	var to_target: Vector2 = target.global_position - global_position
	var distance: float = to_target.length()
	var direction_normal: Vector2 = to_target.normalized()

	var retreat_range: float = monster_data.retreat_range if monster_data else 0.0
	var attack_range: float = get_attack_range()

	if retreat_range > 0.0 and distance < retreat_range:
		velocity = velocity.move_toward(-direction_normal * get_speed(), acceleration)
	elif distance > attack_range or not Perception.can_see(self, target):
		velocity = velocity.move_toward(direction_normal * get_speed(), acceleration)
	else:
		velocity = velocity.move_toward(Vector2.ZERO, acceleration)

func get_attack_range() -> float:
	return monster_data.attack_range if monster_data else 200.0
