class_name DungeonTorch
extends Node2D

## Small pixel torch with a flickering, shadow casting light. `standing`
## draws a floor brazier instead of a wall bracket. The flame is unshaded so
## it glows in the dark.

const LIGHT_TEXTURE := preload("res://Assets/Sprites/Light/light.png")

var color := Color(1.0, 0.6, 0.25)
var standing := false
var light_scale := 0.4
var energy := 0.95

var _light: PointLight2D
var _flame: Node2D
var _time := 0.0
var _seed := 0.0

#------------------------------------------------------------------------------|
static func create(at: Vector2, light_color: Color, is_standing := false, radius_scale := 0.4) -> DungeonTorch:
	var torch := DungeonTorch.new()
	torch.position = at
	torch.color = light_color
	torch.standing = is_standing
	torch.light_scale = radius_scale
	return torch

func _ready() -> void:
	_seed = fmod(position.x * 0.137 + position.y * 0.071, TAU)
	_light = PointLight2D.new()
	_light.texture = LIGHT_TEXTURE
	_light.texture_scale = light_scale
	_light.color = color
	_light.energy = energy
	_light.shadow_enabled = true
	_light.shadow_filter = Light2D.SHADOW_FILTER_PCF5
	_light.position = Vector2(0, -6) if standing else Vector2(0, 6)
	add_child(_light)

	_flame = Node2D.new()
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_flame.material = unshaded
	_flame.draw.connect(_draw_flame)
	add_child(_flame)

func _process(delta: float) -> void:
	_time += delta
	var flicker := sin(_time * 9.0 + _seed) * 0.5 + sin(_time * 23.0 + _seed * 2.0) * 0.3
	_light.energy = energy + flicker * 0.12
	_light.texture_scale = light_scale * (1.0 + flicker * 0.02)
	_flame.queue_redraw()

func _draw() -> void:
	var metal := Color(0.18, 0.15, 0.14)
	if standing:
		# Brazier: bowl on a short stand.
		draw_rect(Rect2(-1, -4, 2, 5), metal)
		draw_rect(Rect2(-3, 1, 6, 1), metal)
		draw_rect(Rect2(-4, -6, 8, 2), metal)
		draw_rect(Rect2(-3, -4, 6, 1), metal.lightened(0.15))
	else:
		# Wall bracket.
		draw_rect(Rect2(-1, -1, 2, 5), metal)
		draw_rect(Rect2(-2, -2, 4, 1), metal.lightened(0.15))

func _draw_flame() -> void:
	var base := Vector2(0, -7) if standing else Vector2(0, -3)
	var tall := 3 + int(_time * 10.0 + _seed) % 2
	var outer := color.lightened(0.1)
	var inner := Color(1.0, 0.95, 0.7)
	_flame.draw_rect(Rect2(base.x - 2, base.y - tall, 4, tall), outer)
	_flame.draw_rect(Rect2(base.x - 1, base.y - tall - 1, 2, 1), outer)
	_flame.draw_rect(Rect2(base.x - 1, base.y - tall + 1, 2, tall - 1), inner)
