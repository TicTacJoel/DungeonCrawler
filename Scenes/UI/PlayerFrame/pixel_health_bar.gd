class_name PixelHealthBar
extends Control

## Pixel-art health bar for the party frames: dark inset, fill with a light
## top edge, a trailing "chip" that shows recent damage, 25% notches and the
## "current / max" value drawn on top.

const CHIP_DELAY := 0.4
const CHIP_SPEED := 0.6 # fraction of the bar per second
const FRAME_COLOR := Color(0.02, 0.02, 0.04)
const EMPTY_COLOR := Color(0.16, 0.1, 0.14)
const EMPTY_SHADE := Color(0.1, 0.06, 0.09)
const CHIP_COLOR := Color(1.0, 0.9, 0.75)
const NOTCH_COLOR := Color(0, 0, 0, 0.35)
const LOW_COLOR := Color(0.85, 0.18, 0.18)
const MID_COLOR := Color(0.95, 0.6, 0.15)

var fill_color := Color(0.3, 0.8, 0.35)
var max_value := 100.0
var value := 100.0
var show_text := true
var text_size := 8

var _shown := 1.0
var _chip := 1.0
var _chip_wait := 0.0

#------------------------------------------------------------------------------|
func _init() -> void:
	custom_minimum_size = Vector2(0, 9)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_health(current: float, maximum: float) -> void:
	max_value = maxf(maximum, 1.0)
	value = clampf(current, 0.0, max_value)

#------------------------------------------------------------------------------|
func _process(delta: float) -> void:
	var ratio := value / max_value
	if ratio < _shown:
		_chip_wait = CHIP_DELAY
	if ratio != _shown:
		_shown = ratio
		queue_redraw()
	if _chip < ratio:
		_chip = ratio
		queue_redraw()
	elif _chip > ratio:
		if _chip_wait > 0.0:
			_chip_wait -= delta
		else:
			_chip = maxf(ratio, _chip - CHIP_SPEED * delta)
		queue_redraw()

func _current_fill() -> Color:
	if _shown < 0.3:
		return LOW_COLOR
	if _shown < 0.6:
		return fill_color.lerp(MID_COLOR, 0.6)
	return fill_color

func _draw() -> void:
	var outer := Rect2(Vector2.ZERO, size).abs()
	outer.size = outer.size.floor()
	draw_rect(outer, FRAME_COLOR)
	var inner := outer.grow(-1)
	if inner.size.x <= 0 or inner.size.y <= 0:
		return
	draw_rect(inner, EMPTY_COLOR)
	draw_rect(Rect2(inner.position, Vector2(inner.size.x, 1)), EMPTY_SHADE) # inset shadow

	var chip_w := roundf(inner.size.x * _chip)
	if chip_w > 0:
		draw_rect(Rect2(inner.position, Vector2(chip_w, inner.size.y)), CHIP_COLOR)

	var fill_w := roundf(inner.size.x * _shown)
	if fill_w > 0:
		var fill := _current_fill()
		draw_rect(Rect2(inner.position, Vector2(fill_w, inner.size.y)), fill)
		draw_rect(Rect2(inner.position, Vector2(fill_w, 1)), fill.lightened(0.35)) # highlight
		draw_rect(Rect2(inner.position + Vector2(0, inner.size.y - 1), Vector2(fill_w, 1)), fill.darkened(0.3))

	for i in range(1, 4): # 25% notches
		var x := inner.position.x + roundf(inner.size.x * i / 4.0)
		draw_rect(Rect2(Vector2(x, inner.position.y + 1), Vector2(1, inner.size.y - 2)), NOTCH_COLOR)

	if show_text:
		var font := get_theme_default_font()
		var font_size := text_size
		var text := "%d / %d" % [ceili(value), roundi(max_value)]
		var text_w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var baseline := Vector2(roundf((size.x - text_w) * 0.5),
			roundf((size.y + font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5))
		draw_string_outline(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 2, FRAME_COLOR)
		draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
