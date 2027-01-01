class_name SpellFX
extends Sprite2D

## Plays a SpellFXSheet tinted with a spell color, then frees itself
## (looping sheets play until their parent goes away, e.g. a projectile).

const SHADER := preload("res://Scenes/Attacks/spell_fx.gdshader")

## One material per color, shared by every FX and particle of that color.
static var _materials: Dictionary = {}
static var _unshaded: CanvasItemMaterial

var sheet: SpellFXSheet
var _time: float = 0.0

#------------------------------------------------------------------------------|
static func create(p_sheet: SpellFXSheet, color: Color, direction: Vector2 = Vector2.ZERO, p_scale: float = 1.0) -> SpellFX:
	var fx := SpellFX.new()
	fx.sheet = p_sheet
	fx.texture = p_sheet.texture
	fx.hframes = maxi(p_sheet.hframes, 1)
	fx.offset = p_sheet.offset
	fx.z_index = p_sheet.z_index
	fx.scale = Vector2.ONE * p_scale
	fx.material = material_for(color)
	if p_sheet.rotate_with_direction and not direction.is_zero_approx():
		fx.rotation = direction.angle()
	return fx

#------------------------------------------------------------------------------|
## Creates the effect under `parent` at a world position.
static func spawn(p_sheet: SpellFXSheet, color: Color, parent: Node, at: Vector2, direction: Vector2 = Vector2.ZERO, p_scale: float = 1.0) -> SpellFX:
	var fx := create(p_sheet, color, direction, p_scale)
	parent.add_child(fx)
	fx.global_position = at
	return fx

#------------------------------------------------------------------------------|
## Shared material for drawn overlays (telegraphs, area flashes, bars) that
## must stay readable in the dark: ignores CanvasModulate and lights.
static func unshaded() -> CanvasItemMaterial:
	if not _unshaded:
		_unshaded = CanvasItemMaterial.new()
		_unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	return _unshaded

static func material_for(color: Color) -> ShaderMaterial:
	var key := color.to_html()
	if not _materials.has(key):
		var mat := ShaderMaterial.new()
		mat.shader = SHADER
		mat.set_shader_parameter("tint", color)
		_materials[key] = mat
	return _materials[key]

#------------------------------------------------------------------------------|
func _process(delta: float) -> void:
	if not sheet:
		return
	_time += delta
	var f := int(_time * sheet.fps)
	if f >= hframes:
		if not sheet.loop:
			queue_free()
			return
		f %= hframes
	frame = f
