class_name ActorHealthBar
extends Node2D

## Small pixel health bar floating above an actor. Reads the parent's
## `health` / `max_health` (replicated, so it works on every peer) and is only
## visible while the actor is hurt but alive. Sits just above the parent's
## Hurtbox if it has one. A short light "chip" trail shows recent damage.

const HEIGHT := 2
const GAP := 3 # pixels between the body's top and the bar
const CHIP_DELAY := 0.35 # seconds the chip waits before it drains
const CHIP_SPEED := 0.8 # fraction of the bar drained per second
const BACK_COLOR := Color(0.06, 0.04, 0.08, 0.9)
const EMPTY_COLOR := Color(0.25, 0.08, 0.1)
const CHIP_COLOR := Color(1.0, 0.85, 0.7)
const FILL_COLOR := Color(0.85, 0.2, 0.2)
const FILL_HIGHLIGHT := Color(1.0, 0.45, 0.4)

@export var width := 16

var _shown_ratio := 1.0 # ratio the fill currently draws
var _chip_ratio := 1.0 # trailing damage marker
var _chip_wait := 0.0
var _top_left := Vector2(-8, -22)

#------------------------------------------------------------------------------|
func _ready() -> void:
	z_index = 20
	material = SpellFX.unshaded()
	_place_above_body()
	visible = false

func _place_above_body() -> void:
	var hurtbox := Hurtbox.of(get_parent())
	var top := -20.0
	var center_x := 0.0
	if hurtbox:
		for child in hurtbox.get_children():
			if child is CollisionShape2D and child.shape:
				var rect: Rect2 = child.shape.get_rect()
				var offset: Vector2 = hurtbox.position + child.position
				top = offset.y + rect.position.y
				center_x = offset.x + rect.get_center().x
				width = maxi(width, roundi(rect.size.x))
				break
	_top_left = Vector2(roundf(center_x - width * 0.5), roundf(top) - GAP - HEIGHT)

#------------------------------------------------------------------------------|
func _process(delta: float) -> void:
	var parent := get_parent()
	var max_hp := float(parent.get("max_health"))
	var hp := float(parent.get("health"))
	if max_hp <= 0.0 or hp <= 0.0 or hp >= max_hp or parent.get("is_dead") == true:
		visible = false
		_shown_ratio = 1.0
		_chip_ratio = 1.0
		return
	visible = true

	var ratio := clampf(hp / max_hp, 0.0, 1.0)
	if ratio < _shown_ratio:
		_chip_wait = CHIP_DELAY # fresh hit: hold the chip a moment
	_shown_ratio = ratio
	if _chip_ratio < ratio:
		_chip_ratio = ratio # healed
	elif _chip_ratio > ratio:
		if _chip_wait > 0.0:
			_chip_wait -= delta
		else:
			_chip_ratio = maxf(ratio, _chip_ratio - CHIP_SPEED * delta)
	queue_redraw()

func _draw() -> void:
	var size := Vector2(width, HEIGHT)
	draw_rect(Rect2(_top_left - Vector2.ONE, size + Vector2(2, 2)), BACK_COLOR)
	draw_rect(Rect2(_top_left, size), EMPTY_COLOR)
	var chip := roundi(width * _chip_ratio)
	if chip > 0:
		draw_rect(Rect2(_top_left, Vector2(chip, HEIGHT)), CHIP_COLOR)
	var filled := maxi(1, roundi(width * _shown_ratio))
	draw_rect(Rect2(_top_left, Vector2(filled, HEIGHT)), FILL_COLOR)
	draw_rect(Rect2(_top_left, Vector2(filled, 1)), FILL_HIGHLIGHT)
