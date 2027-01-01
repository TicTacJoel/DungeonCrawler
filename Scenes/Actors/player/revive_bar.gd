class_name ReviveBar
extends Node2D

## Pixel bar above a downed player showing revive progress. Visible on every
## peer while the parent is downed, so allies see who needs help.

const WIDTH := 20
const HEIGHT := 3
const OFFSET := Vector2(-10, -24) # top-left, relative to the player's feet
const BACK_COLOR := Color(0.08, 0.06, 0.1, 0.85)
const EMPTY_COLOR := Color(0.35, 0.12, 0.12)
const FILL_COLOR := Color(0.45, 0.95, 0.45)

#------------------------------------------------------------------------------|
func _ready() -> void:
	z_index = 20
	material = SpellFX.unshaded()

func _process(_delta: float) -> void:
	# Alone there's nobody to revive you (that's a game over), so no bar.
	visible = get_parent().get("is_downed") == true and get_tree().get_nodes_in_group("player").size() > 1
	if visible:
		queue_redraw()

func _draw() -> void:
	var progress: float = clampf(get_parent().get("revive_progress"), 0.0, 1.0)
	draw_rect(Rect2(OFFSET - Vector2.ONE, Vector2(WIDTH + 2, HEIGHT + 2)), BACK_COLOR)
	draw_rect(Rect2(OFFSET, Vector2(WIDTH, HEIGHT)), EMPTY_COLOR)
	var filled := roundi(WIDTH * progress)
	if filled > 0:
		draw_rect(Rect2(OFFSET, Vector2(filled, HEIGHT)), FILL_COLOR)
	# little "+" above the bar so allies read it as "revive me"
	var plus := OFFSET + Vector2(WIDTH * 0.5 - 1.0, -4) # center pixel of a 3x3 plus
	draw_rect(Rect2(plus + Vector2(0, -1), Vector2(1, 3)), FILL_COLOR)
	draw_rect(Rect2(plus + Vector2(-1, 0), Vector2(3, 1)), FILL_COLOR)
