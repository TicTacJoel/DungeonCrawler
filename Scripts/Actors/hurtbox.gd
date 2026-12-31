class_name Hurtbox
extends Area2D

## Body-sized hit area of an actor. Add it as a child named "Hurtbox" with
## one CollisionShape2D (circle, capsule or rectangle, unrotated) that
## covers the whole sprite.
##  - Projectiles hit it (area_entered), not just the small feet collider.
##  - Spell shapes measure their distance to its closest point instead of
##    the actor's origin at its feet (Hurtbox.closest_point_on()).
##  - Enemies use its center as their eyes for line of sight.
## Actors without a Hurtbox fall back to their global_position.

const NODE_NAME := "Hurtbox"

var _shape_node: CollisionShape2D

#------------------------------------------------------------------------------|
func _ready() -> void:
	add_to_group("hurtbox")
	monitoring = false # it is only ever hit, never looks for anything itself
	collision_mask = 0
	for child in get_children():
		if child is CollisionShape2D:
			_shape_node = child
			break

#------------------------------------------------------------------------------|
static func of(node: Node) -> Hurtbox:
	return node.get_node_or_null(NODE_NAME) as Hurtbox

## Middle of the actor's body (its origin is at the feet).
static func center_of(node: Node2D) -> Vector2:
	var hurtbox := of(node)
	return hurtbox.center() if hurtbox else node.global_position

## Point of the actor's body closest to `point` (`point` itself if inside).
static func closest_point_on(node: Node2D, point: Vector2) -> Vector2:
	var hurtbox := of(node)
	return hurtbox.closest_point(point) if hurtbox else node.global_position

#------------------------------------------------------------------------------|
func center() -> Vector2:
	return _shape_node.global_position if _shape_node else global_position

func closest_point(point: Vector2) -> Vector2:
	if not _shape_node or not _shape_node.shape:
		return global_position
	var c := center()
	var shape := _shape_node.shape

	if shape is CircleShape2D:
		var r: float = (shape as CircleShape2D).radius
		var d := point - c
		return point if d.length() <= r else c + d.normalized() * r

	if shape is RectangleShape2D:
		var half: Vector2 = (shape as RectangleShape2D).size * 0.5
		return point.clamp(c - half, c + half)

	if shape is CapsuleShape2D:
		var capsule := shape as CapsuleShape2D
		var half_axis := maxf(capsule.height * 0.5 - capsule.radius, 0.0)
		var axis_point := Geometry2D.get_closest_point_to_segment(point, c + Vector2(0, -half_axis), c + Vector2(0, half_axis))
		var d := point - axis_point
		return point if d.length() <= capsule.radius else axis_point + d.normalized() * capsule.radius

	return c
