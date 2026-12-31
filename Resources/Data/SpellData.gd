extends Resource
class_name SpellData

enum SpellType {
	DAMAGE,
	HEAL,
	BUFF,
	DEBUFF
}

@export var spell_name: String
## One or two sentences for the spell bar tooltip.
@export_multiline var description: String = ""
@export var spell_type: SpellType
@export var icon: Texture2D
@export var cooldown: float = 1.0
@export var cast_range: float = 500.0
@export var mana_cost: float = 0.0
## Casting this ends the caster's stealth, and the spell gets the stealth's ambush bonus.
@export var breaks_stealth: bool = true

# Components
@export var targeting: SpellTargeting
@export var delivery: SpellDelivery
@export var shape: SpellShape
@export var effects: Array[SpellEffect] = []
@export var cosmetics: SpellCosmetics

#------------------------------------------------------------------------------|
# Tooltip info. Everything is read from the components, so the tooltip can't
# drift from what the spell actually does.

## World pixels per displayed meter (one floor tile).
const PIXELS_PER_METER := 16.0

## [label, value] rows; rows that don't apply to this spell are left out.
func get_tooltip_stats() -> Array:
	var rows := []
	var damage := get_damage_text()
	if damage != "":
		rows.append(["Damage", damage])
	rows.append(["Range", get_range_text()])
	var area := get_area_text()
	if area != "":
		rows.append(["Area", area])
	for effect in effects:
		if effect is EffectStatus and (effect as EffectStatus).status is StatusChill:
			var chill := (effect as EffectStatus).status as StatusChill
			rows.append(["Slow", "%d%% for %ss" % [roundi((1.0 - chill.speed_multiplier) * 100.0), String.num(chill.duration, 1)]])
	rows.append(["Mana", str(int(mana_cost)) if mana_cost > 0.0 else "No cost"])
	rows.append(["Cooldown", "%ss" % String.num(cooldown, 1)])
	return rows

func get_damage_text() -> String:
	var parts: Array[String] = []
	var direct := 0.0
	for effect in effects:
		if effect is EffectDamage:
			direct += (effect as EffectDamage).amount
	if direct > 0.0:
		parts.append(String.num(direct, 0))
	for effect in effects:
		if effect is EffectStatus and (effect as EffectStatus).status is StatusDamageOverTime:
			var dot := (effect as EffectStatus).status as StatusDamageOverTime
			var ticks := floori(dot.duration / maxf(dot.tick_interval, 0.01))
			parts.append("%s over %ss" % [String.num(dot.damage_per_tick * ticks, 0), String.num(dot.duration, 1)])
	return " + ".join(parts)

func get_range_text() -> String:
	if targeting is TargetingSelf:
		return "Self"
	if delivery is DeliveryProjectile:
		var projectile := delivery as DeliveryProjectile
		return _meters(projectile.speed * projectile.lifetime)
	if shape is ShapeCone:
		return "Melee, " + _meters((shape as ShapeCone).radius)
	if shape is ShapeLine:
		return _meters((shape as ShapeLine).length)
	if targeting is TargetingFacing:
		return _meters((targeting as TargetingFacing).distance)
	return _meters(cast_range)

func get_area_text() -> String:
	if not shape or shape.affects_group == "self":
		return ""
	if shape is ShapeCircle:
		return _meters((shape as ShapeCircle).radius) + " radius"
	if shape is ShapeCone:
		return "%s° cone" % String.num((shape as ShapeCone).angle_degrees, 0)
	if shape is ShapeLine:
		return _meters((shape as ShapeLine).width) + " wide line"
	return "Single target"

static func _meters(pixels: float) -> String:
	return "%s m" % String.num(snappedf(pixels / PIXELS_PER_METER, 0.5), 1)
