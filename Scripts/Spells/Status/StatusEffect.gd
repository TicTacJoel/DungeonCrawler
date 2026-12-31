class_name StatusEffect
extends Resource

## A timed buff/debuff, applied through EffectStatus and run by the target's
## StatusHolder. The resource is shared: per-target state (time left, next
## tick) lives in the holder, so don't store runtime state here.
##
## Spells resolve on every peer, so statuses run on every peer too. Gameplay
## that must count once (damage) goes through take_damage(), which already
## applies only on the authoritative peer.

## Re-applying the same id refreshes the duration instead of stacking.
@export var id: StringName = &""
@export var duration: float = 3.0
## Seconds between on_tick() calls; 0 = never ticks.
@export var tick_interval: float = 0.0

## Multiplied into the target's sprite self_modulate while active
## (StatusHolder combines all active statuses).
func get_tint() -> Color:
	return Color.WHITE

## Multiplied into the target's movement speed while active.
func get_speed_multiplier() -> float:
	return 1.0

func on_apply(_target: Node) -> void:
	pass

func on_tick(_target: Node, _source: Node) -> void:
	pass

func on_remove(_target: Node) -> void:
	pass
