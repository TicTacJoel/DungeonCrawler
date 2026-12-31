class_name EffectDamage
extends SpellEffect

@export var amount: float = 10.0

func apply(caster: Node, target: Node, _point: Vector2) -> void:
	if target.has_method("take_damage"):
		# Casters can scale their outgoing damage (e.g. a rogue's ambush).
		var multiplier: float = 1.0
		if is_instance_valid(caster) and "damage_multiplier" in caster:
			multiplier = caster.get("damage_multiplier")
		target.take_damage(amount * multiplier)
