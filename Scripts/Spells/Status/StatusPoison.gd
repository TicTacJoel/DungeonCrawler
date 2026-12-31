class_name StatusPoison
extends StatusDamageOverTime

## Poison: slow, long damage over time (Poison Strike).

func _init() -> void:
	id = &"poison"
	duration = 5.0
	tick_interval = 1.0
	damage_per_tick = 4.0
	color = Color(0.45, 0.9, 0.25)
