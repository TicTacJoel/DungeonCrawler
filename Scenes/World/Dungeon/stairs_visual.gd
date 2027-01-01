class_name StairsVisual
extends Node2D

## Pixel stairs going down into darkness, with a soft glow so players find
## the exit in the fog. Centered on its position, `size` in pixels.

const LIGHT_TEXTURE := preload("res://Assets/Sprites/Light/light.png")

var size := Vector2(48, 48)
var glow_color := Color(0.45, 0.7, 1.0)

func _ready() -> void:
	z_index = -8
	var light := PointLight2D.new()
	light.texture = LIGHT_TEXTURE
	light.texture_scale = 0.3
	light.color = glow_color
	light.energy = 0.8
	add_child(light)

func _draw() -> void:
	var top_left := -size * 0.5
	var frame := Color(0.2, 0.2, 0.22)
	draw_rect(Rect2(top_left - Vector2(2, 2), size + Vector2(4, 4)), frame)
	var steps := 6
	var step_h := size.y / steps
	for i in steps:
		# Each step further down is darker and a bit narrower.
		var t := float(i) / (steps - 1)
		var inset := roundf(t * 6.0)
		var shade := Color(0.55, 0.55, 0.58).lerp(Color(0.03, 0.03, 0.05), t)
		var rect := Rect2(top_left.x + inset, top_left.y + i * step_h, size.x - inset * 2.0, step_h)
		draw_rect(rect, shade)
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, 1)), shade.lightened(0.25))
