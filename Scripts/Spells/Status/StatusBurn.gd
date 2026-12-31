class_name StatusBurn
extends StatusDamageOverTime

## Burn: short, fast damage over time (Fireball).

func _init() -> void:
	id = &"burn"
	duration = 3.0
	tick_interval = 1.0
	damage_per_tick = 4.0
	color = Color(1.0, 0.5, 0.15)
