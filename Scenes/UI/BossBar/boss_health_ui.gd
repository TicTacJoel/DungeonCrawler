class_name BossHealthUI
extends Control

## Big boss health bar at the top of the screen, shown by the BossArena
## while the fight runs. Follows the boss' replicated health on every peer.

const PixelHealthBarScript := preload("res://Scenes/UI/PlayerFrame/pixel_health_bar.gd")
const WIDTH := 260

var boss: Node2D
var _bar: PixelHealthBarScript
var _name_label: Label
var _phase_marker: float = 0.0
var _marker: Control

static func create(p_boss: Node2D) -> BossHealthUI:
	var ui := BossHealthUI.new()
	ui.boss = p_boss
	return ui

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 0.5
	anchor_right = 0.5
	offset_left = -WIDTH * 0.5
	offset_right = WIDTH * 0.5
	offset_top = 6
	offset_bottom = 30

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	box.size = Vector2(WIDTH, 24)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)

	_name_label = Label.new()
	_name_label.text = str(boss.get("display_name")) if boss else "Boss"
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.add_theme_font_size_override("font_size", 10)
	_name_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.75))
	_name_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_name_label.add_theme_constant_override("outline_size", 3)
	box.add_child(_name_label)

	_bar = PixelHealthBarScript.new()
	_bar.custom_minimum_size = Vector2(WIDTH, 10)
	_bar.text_size = 8
	var definition = boss.get("definition") if boss else null
	if definition:
		_bar.fill_color = definition.bar_color
		_phase_marker = definition.phase_two_threshold
	else:
		_bar.fill_color = Color(0.8, 0.2, 0.2)
	box.add_child(_bar)

	# Drawn over the bar: where the boss enrages.
	_marker = Control.new()
	_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marker.set_anchors_preset(Control.PRESET_FULL_RECT)
	_marker.draw.connect(_draw_marker)
	add_child(_marker)

	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.4)

func _process(_delta: float) -> void:
	if not is_instance_valid(boss):
		return
	_bar.set_health(float(boss.get("health")), float(boss.get("max_health")))
	if boss.get("phase") == 2 and not _name_label.text.ends_with("(Enraged)"):
		_name_label.text += "  (Enraged)"
		_name_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35))
	_marker.queue_redraw()

func _draw_marker() -> void:
	if _phase_marker <= 0.0 or not _bar:
		return
	var rect := _bar.get_global_rect()
	var origin := _marker.get_global_rect().position
	var x := rect.position.x - origin.x + roundf(rect.size.x * _phase_marker)
	var y := rect.position.y - origin.y
	_marker.draw_rect(Rect2(x, y - 2, 1, rect.size.y + 4), Color(1.0, 0.9, 0.6, 0.9))
