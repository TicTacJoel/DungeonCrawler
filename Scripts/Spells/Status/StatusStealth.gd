class_name StatusStealth
extends StatusEffect

## Enemies ignore a stealthed actor (Perception.is_targetable). Casting a
## spell with SpellData.breaks_stealth ends it, and that spell deals
## `ambush_multiplier` damage (see player.gd rpc_cast_spell).

@export var ambush_multiplier: float = 2.0
## Sprite alpha while hidden (allies and you still see a faint outline).
@export var alpha: float = 0.35

func _init() -> void:
	id = &"stealth"
	duration = 6.0

func get_tint() -> Color:
	return Color(1, 1, 1, alpha)
