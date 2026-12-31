class_name StatusChill
extends StatusEffect

## Chill: the target moves slower (Frostbolt). Movement code multiplies its
## speed by StatusHolder.speed_multiplier(), which includes this.

## Movement speed while chilled, e.g. 0.5 = half speed.
@export_range(0.05, 1.0, 0.05) var speed_multiplier: float = 0.5
@export var color: Color = Color(0.55, 0.8, 1.0)
@export var tint_strength: float = 0.5

func _init() -> void:
	id = &"chill"
	# Keep this below the cooldown of whatever applies it, or one caster can
	# keep a target slowed forever.
	duration = 1.5

func get_tint() -> Color:
	return Color.WHITE.lerp(color, tint_strength)

func get_speed_multiplier() -> float:
	return speed_multiplier
