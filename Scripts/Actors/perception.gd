class_name Perception
extends RefCounted

## What monsters can see. Server-side only (that's where the AI runs).

const ENVIRONMENT_MASK := 1 # physics layer 1: walls block sight
## How long a monster keeps chasing a target it just lost sight of, so
## stepping past a doorframe doesn't instantly drop aggro.
const MEMORY_SECONDS := 1.0

#------------------------------------------------------------------------------|
## true if no wall is between the two bodies' centers.
static func can_see(viewer: Node2D, target: Node2D) -> bool:
	if not viewer.is_inside_tree() or not target.is_inside_tree():
		return false
	var query := PhysicsRayQueryParameters2D.create(
		Hurtbox.center_of(viewer), Hurtbox.center_of(target), ENVIRONMENT_MASK)
	return viewer.get_world_2d().direct_space_state.intersect_ray(query).is_empty()

## Can this candidate be chased at all (exists, not downed, not stealthed)?
static func is_targetable(candidate: Node) -> bool:
	return is_instance_valid(candidate) and candidate.get("is_downed") != true \
			and not StatusHolder.has_status(candidate, &"stealth")

#------------------------------------------------------------------------------|
## Picks the target among the bodies inside the detection area: the current
## target if it's still visible, else the first visible one. A target that
## just went out of sight is kept while `memory_left` > 0.
## Returns [target, memory_left].
static func pick_target(viewer: Node2D, candidates: Array, current: Node2D, memory_left: float, delta: float) -> Array:
	if current and candidates.has(current) and is_targetable(current) and can_see(viewer, current):
		return [current, MEMORY_SECONDS]
	for candidate in candidates:
		if candidate != current and is_targetable(candidate) and can_see(viewer, candidate):
			return [candidate, MEMORY_SECONDS]
	if current and candidates.has(current) and is_targetable(current) and memory_left > 0.0:
		return [current, memory_left - delta]
	return [null, 0.0]
