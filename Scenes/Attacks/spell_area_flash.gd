class_name SpellAreaFlash
extends Node2D

## Shows a spell's real area when it lands: the shape's outline grows out
## from the impact point as a 1px line with a faint fill, then fades.
## The line is drawn as whole-pixel rects so it matches the pixel art at
## any radius. It uses the same SpellShape geometry that picks the targets,
## so what players see is exactly what was hit.

const DURATION := 0.4
const GROW_PART := 0.45 # share of DURATION spent expanding

var outline: PackedVector2Array
var color: Color = Color.WHITE
var _age: float = 0.0

#------------------------------------------------------------------------------|
## Returns null for shapes without an area (self / zero-size).
static func create(shape: SpellShape, at: Vector2, forward: Vector2, p_color: Color) -> SpellAreaFlash:
	var points := shape.get_outline(forward)
	if points.size() < 3:
		return null
	# Big circles need more segments than the telegraph default, or the
	# facets show up as straight runs of pixels.
	if shape is ShapeCircle:
		var radius: float = (shape as ShapeCircle).radius
		points = SpellShape._circle_outline(radius, clampi(int(radius * 0.6), 24, 96))
	var flash := SpellAreaFlash.new()
	flash.outline = points
	flash.color = p_color
	flash.position = at.round()
	flash.z_index = -5 # above the floor, below actors (like ShapeTelegraph)
	flash.material = SpellFX.unshaded()
	return flash

#------------------------------------------------------------------------------|
func _process(delta: float) -> void:
	_age += delta
	if _age >= DURATION:
		queue_free()
		return
	queue_redraw()

#------------------------------------------------------------------------------|
func _draw() -> void:
	var k := _age / DURATION
	var grow := 1.0 - pow(1.0 - minf(k / GROW_PART, 1.0), 3.0)
	var fade := 1.0 - clampf((k - GROW_PART) / (1.0 - GROW_PART), 0.0, 1.0)
	if grow < 0.05:
		return

	var scaled := PackedVector2Array()
	for p in outline:
		scaled.append(p * grow)

	var fill := color
	fill.a = 0.16 * fade
	draw_colored_polygon(scaled, fill)

	var edge := color.lerp(Color.WHITE, 0.45)
	edge.a = 0.9 * fade
	var n := scaled.size()
	for i in n:
		_pixel_line(scaled[i].round(), scaled[(i + 1) % n].round(), edge)

#------------------------------------------------------------------------------|
## Bresenham line of 1x1 rects.
func _pixel_line(a: Vector2, b: Vector2, c: Color) -> void:
	var x0 := int(a.x)
	var y0 := int(a.y)
	var x1 := int(b.x)
	var y1 := int(b.y)
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	while true:
		draw_rect(Rect2(x0, y0, 1, 1), c)
		if x0 == x1 and y0 == y1:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy
