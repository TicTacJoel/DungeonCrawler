#------------------------------------------------------------------------------|
# Individual player frame class: compact pixel panel with class icon, name and
# a PixelHealthBar. Accent color comes from the class.
class_name PlayerFrame
extends PanelContainer

const PixelHealthBarScript := preload("res://Scenes/UI/PlayerFrame/pixel_health_bar.gd")

const FRAME_WIDTH := 132
const ICON_SIZE := 20
const LOCAL_FRAME_WIDTH := 168
const LOCAL_ICON_SIZE := 28
const BG_COLOR := Color(0.07, 0.06, 0.09, 0.88)
const SLOT_COLOR := Color(0.03, 0.03, 0.05, 1.0)

var player_name_label: Label
var health_bar: PixelHealthBarScript
var class_icon: TextureRect
var class_data: ClassData

var _panel_style: StyleBoxFlat
var _slot_style: StyleBoxFlat
var is_local := false

#------------------------------------------------------------------------------|
func _init():
	custom_minimum_size = Vector2(FRAME_WIDTH, 0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_create_ui()

#------------------------------------------------------------------------------|
func _create_ui():
	_panel_style = _box(BG_COLOR, Color(0.35, 0.35, 0.4), 3)
	add_theme_stylebox_override("panel", _panel_style)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 4)
	add_child(hbox)

	# Icon in a dark slot
	var slot := PanelContainer.new()
	_slot_style = _box(SLOT_COLOR, Color(0.35, 0.35, 0.4), 1)
	slot.add_theme_stylebox_override("panel", _slot_style)
	slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(slot)

	class_icon = TextureRect.new()
	class_icon.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
	class_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	class_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	class_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	slot.add_child(class_icon)

	# Name + health bar
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 1)
	hbox.add_child(vbox)

	player_name_label = Label.new()
	player_name_label.text = "Player"
	player_name_label.add_theme_font_size_override("font_size", 8)
	player_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	player_name_label.add_theme_constant_override("outline_size", 2)
	player_name_label.clip_text = true
	vbox.add_child(player_name_label)

	health_bar = PixelHealthBarScript.new()
	health_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(health_bar)

static func _box(bg: Color, border: Color, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_content_margin_all(margin)
	style.anti_aliasing = false
	return style

#------------------------------------------------------------------------------|
## The local player's own frame: bigger, drawn first (see player_frames.gd).
func set_local(value: bool) -> void:
	is_local = value
	var width := LOCAL_FRAME_WIDTH if value else FRAME_WIDTH
	var icon := LOCAL_ICON_SIZE if value else ICON_SIZE
	custom_minimum_size = Vector2(width, 0)
	class_icon.custom_minimum_size = Vector2(icon, icon)
	_panel_style.set_content_margin_all(4 if value else 3)
	player_name_label.add_theme_font_size_override("font_size", 10 if value else 8)
	health_bar.custom_minimum_size = Vector2(0, 12 if value else 9)
	health_bar.text_size = 9 if value else 8
	health_bar.queue_redraw()

#------------------------------------------------------------------------------|
func setup(p_name: String, p_class_data: ClassData):
	class_data = p_class_data
	player_name_label.text = p_name

	if p_class_data:
		if p_class_data.icon:
			class_icon.texture = p_class_data.icon
		var accent: Color = p_class_data.color
		_panel_style.border_color = accent.darkened(0.35)
		_slot_style.border_color = accent.darkened(0.5)
		player_name_label.add_theme_color_override("font_color", accent.lightened(0.45))
		health_bar.fill_color = accent
		health_bar.set_health(p_class_data.max_health, p_class_data.max_health)

#------------------------------------------------------------------------------|
func update_health(current: float, maximum: float):
	if health_bar:
		health_bar.set_health(current, maximum)
