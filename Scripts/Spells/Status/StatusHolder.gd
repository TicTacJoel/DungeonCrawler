class_name StatusHolder
extends Node

## The active StatusEffects on one actor. Created on demand as a child named
## "StatusHolder", so its node path is the same on every peer.

const NODE_NAME := "StatusHolder"

## id -> { status, time_left, tick_left, source }
var _active: Dictionary = {}

#------------------------------------------------------------------------------|
static func of(target: Node, create: bool = true) -> StatusHolder:
	var holder := target.get_node_or_null(NODE_NAME) as StatusHolder
	if not holder and create:
		holder = StatusHolder.new()
		holder.name = NODE_NAME
		target.add_child(holder)
	return holder

static func has_status(target: Node, id: StringName) -> bool:
	var holder := of(target, false)
	return holder != null and holder._active.has(id)

## Ends a status early. Returns it, or null if the target didn't have it.
static func remove_status(target: Node, id: StringName) -> StatusEffect:
	var holder := of(target, false)
	if not holder or not holder._active.has(id):
		return null
	var status: StatusEffect = holder._active[id].status
	holder._active.erase(id)
	status.on_remove(target)
	holder._refresh_tint()
	return status

## Drops every status at once, skipping on_remove (used when an actor
## dies, so DoTs stop ticking on the corpse).
static func clear(target: Node) -> void:
	var holder := of(target, false)
	if holder:
		holder._active.clear()
		holder._refresh_tint()
		holder.set_process(false)

## Product of every active status' speed multiplier (1.0 = normal speed).
static func speed_multiplier(target: Node) -> float:
	var holder := of(target, false)
	if not holder:
		return 1.0
	var multiplier := 1.0
	for entry in holder._active.values():
		multiplier *= (entry.status as StatusEffect).get_speed_multiplier()
	return multiplier

#------------------------------------------------------------------------------|
func add(status: StatusEffect, source: Node) -> void:
	var previous: Dictionary = _active.get(status.id, {})
	if previous.is_empty():
		status.on_apply(get_parent())
	_active[status.id] = {
		"status": status,
		"time_left": status.duration,
		"tick_left": previous.get("tick_left", status.tick_interval),
		"source": source,
	}
	_refresh_tint()

#------------------------------------------------------------------------------|
func _process(delta: float) -> void:
	var target := get_parent()
	for id in _active.keys():
		if not _active.has(id): # removed by an earlier tick this frame
			continue
		var entry: Dictionary = _active[id]
		var status: StatusEffect = entry.status
		if status.tick_interval > 0.0:
			entry.tick_left -= delta
			while entry.tick_left <= 0.0 and _active.has(id):
				entry.tick_left += status.tick_interval
				status.on_tick(target, entry.source)
		entry.time_left -= delta
		if entry.time_left <= 0.0 and _active.has(id):
			_active.erase(id)
			status.on_remove(target)
			_refresh_tint()

#------------------------------------------------------------------------------|
## The target's sprite self_modulate is owned by statuses: the product of
## all active tints (poison green, chill blue, stealth alpha, ...).
func _refresh_tint() -> void:
	var sprite := get_parent().get_node_or_null("Sprite2D") as CanvasItem
	if not sprite:
		return
	var tint := Color.WHITE
	for entry in _active.values():
		tint *= (entry.status as StatusEffect).get_tint()
	sprite.self_modulate = tint
