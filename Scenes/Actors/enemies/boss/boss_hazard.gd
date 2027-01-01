class_name BossHazard
extends Node2D

## Telegraphed impacts that resolve on their own while the boss keeps moving
## (falling rocks, meteors). Created on every peer by Boss.rpc_spawn_hazard
## with identical points; each peer resolves the spell locally, and as
## usual only a player's own peer applies damage to that player.
## With `spell` null it only shows the circles (summoning runes).

var source: Node2D
var spell: SpellData
var points: PackedVector2Array
var telegraph_time: float = 1.0
var shape_override: SpellShape
var color: Color = Color(1.0, 0.15, 0.1)

var _time_left: float = 0.0
var _telegraphs: Array[ShapeTelegraph] = []

#------------------------------------------------------------------------------|
static func create(p_source: Node2D, p_spell: SpellData, p_points: PackedVector2Array,
		p_telegraph_time: float, p_shape: SpellShape = null, p_color: Color = Color(1.0, 0.15, 0.1)) -> BossHazard:
	var hazard := BossHazard.new()
	hazard.source = p_source
	hazard.spell = p_spell
	hazard.points = p_points
	hazard.telegraph_time = p_telegraph_time
	hazard.shape_override = p_shape
	hazard.color = p_color
	return hazard

func _ready() -> void:
	_time_left = telegraph_time
	var shape: SpellShape = shape_override if shape_override else (spell.shape if spell else null)
	if not shape:
		return
	for point in points:
		var telegraph := ShapeTelegraph.create(shape, point, Vector2.DOWN)
		telegraph.color = color
		add_child(telegraph)
		_telegraphs.append(telegraph)

func _process(delta: float) -> void:
	_time_left -= delta
	var progress := 1.0 - _time_left / maxf(telegraph_time, 0.01)
	for telegraph in _telegraphs:
		telegraph.progress = progress
	if _time_left <= 0.0:
		_resolve()

func _resolve() -> void:
	set_process(false)
	if spell and spell.delivery:
		# The boss may have died meanwhile; the hazard then stands in as caster.
		var caster: Node2D = self
		if is_instance_valid(source) and source.get("state") != Boss.BossState.DEAD:
			caster = source
		for point in points:
			spell.delivery.execute(caster, spell, point, point)
	queue_free()
