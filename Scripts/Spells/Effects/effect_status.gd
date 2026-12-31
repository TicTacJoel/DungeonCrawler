class_name EffectStatus
extends SpellEffect

## Applies a StatusEffect (poison, stealth, ...) to each target. Re-applying
## the same status refreshes its duration.
@export var status: StatusEffect

func apply(caster: Node, target: Node, _point: Vector2) -> void:
	if status and is_instance_valid(target):
		StatusHolder.of(target).add(status, caster)
