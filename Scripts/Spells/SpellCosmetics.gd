class_name SpellCosmetics
extends Resource

## How a spell looks and sounds. FX sheets (SpellFXSheet) are grayscale and
## shared between spells. `color` tints all of them, plus the sparks and the
## splash-range flash, so recoloring a spell only takes this one field.

const SPARK_TEXTURE_PATH := "res://Assets/Sprites/Spells/FX/fx_spark.png"
const LIGHT_TEXTURE_PATH := "res://Assets/Sprites/Light/light.png"

## Tint for every FX sheet, impact sparks and the area flash.
@export var color: Color = Color.WHITE

@export_group("Cast")
@export var cast_sfx: AudioStream
## Played at the caster when casting, e.g. a rune circle at their feet.
@export var cast_fx: SpellFXSheet
## Attach the cast FX to the caster so it moves with them. Turn off for
## spells that move the caster (Blink), so the puff stays where they left.
@export var cast_fx_follows_caster: bool = true
@export var cast_animation: StringName = &""

@export_group("Travel")
## Looping sprite on projectiles. It faces the flight direction if the sheet rotates.
@export var travel_fx: SpellFXSheet

@export_group("Impact")
@export var impact_sfx: AudioStream
@export var impact_fx: SpellFXSheet
## Whole-number scale keeps the pixel grid (bosses, big AoEs).
@export var impact_fx_scale: float = 1.0
## Push the impact FX this far along the aim direction (melee swings that
## resolve at the caster but should show in front of them).
@export var impact_fx_forward_offset: float = 0.0
## Screen-space offset for the impact FX, e.g. (0, -8) to sit at body height
## instead of the feet.
@export var impact_fx_offset: Vector2 = Vector2.ZERO
## Number of spark particles that burst from the impact point (0 = none).
@export var impact_sparks: int = 0
## Flash the spell shape's outline on impact, so players see the splash range.
@export var show_area: bool = false
## Play the impact at the caster instead of the resolve point (Blink arrival,
## self buffs). Impacts play after effects, so a teleported caster has moved.
@export var impact_at_caster: bool = false
## Extra custom scene spawned at the impact point.
@export var impact_particles: PackedScene
@export var screenshake_strength: float = 0.0
@export var screenshake_duration: float = 0.0

@export_group("Light")
## Brightness of the colored light flash on impact (0 = none). It lights up
## the fog and walls around the hit; its size follows the spell's area.
@export var impact_light: float = 1.2
## Brightness of the small flash at the caster when casting (0 = none).
@export var cast_light: float = 0.6

@export_group("Audio")
## Each play picks a random pitch in 1 ± this, so repeats don't sound identical.
@export_range(0.0, 0.5, 0.01) var pitch_variation: float = 0.08

#------------------------------------------------------------------------------|
## Played once when the caster casts the spell, before delivery executes.
func play_cast(caster: Node2D, direction: Vector2 = Vector2.ZERO) -> void:
	if cast_sfx:
		_play_sfx(caster, cast_sfx)
	if cast_fx:
		if cast_fx_follows_caster:
			caster.add_child(SpellFX.create(cast_fx, color, direction))
		else:
			SpellFX.spawn(cast_fx, color, SpellDelivery.world_of(caster), caster.global_position, direction)
	if cast_light > 0.0:
		_flash_light(SpellDelivery.world_of(caster), caster.global_position + Vector2(0, -8), cast_light, 0.14, 0.25)
	if cast_animation != &"":
		var anim := caster.get_node_or_null("AnimatedSprite2D") as AnimationPlayer
		if anim and anim.has_animation(cast_animation):
			anim.play(cast_animation)

#------------------------------------------------------------------------------|
## Played once at the point a spell resolves against its targets.
func play_impact(caster: Node2D, point: Vector2, forward: Vector2 = Vector2.ZERO, shape: SpellShape = null) -> void:
	var at := caster.global_position if impact_at_caster else point
	var world := SpellDelivery.world_of(caster)

	if impact_sfx:
		_play_sfx(caster, impact_sfx, at)
	if impact_fx:
		var fx_at := at + impact_fx_offset
		if impact_fx_forward_offset != 0.0 and not forward.is_zero_approx():
			fx_at += forward.normalized() * impact_fx_forward_offset
		SpellFX.spawn(impact_fx, color, world, fx_at, forward, impact_fx_scale)
	if impact_sparks > 0:
		_spawn_sparks(world, at)
	if show_area and shape:
		var flash := SpellAreaFlash.create(shape, at, forward, color)
		if flash:
			world.add_child(flash)
	if impact_light > 0.0:
		_flash_light(world, at, impact_light, _light_scale_for(shape), 0.4)
	if impact_particles:
		var fx := impact_particles.instantiate()
		fx.global_position = at
		world.add_child(fx)
	if screenshake_strength > 0.0 and caster.has_method("camera_shake"):
		caster.camera_shake(screenshake_strength, screenshake_duration)

#------------------------------------------------------------------------------|
func _play_sfx(caster: Node2D, stream: AudioStream, at_point: Variant = null) -> void:
	var player := AudioStreamPlayer2D.new()
	player.stream = stream
	player.pitch_scale = 1.0 + randf_range(-pitch_variation, pitch_variation)
	SpellDelivery.world_of(caster).add_child(player)
	player.global_position = at_point if at_point is Vector2 else caster.global_position
	player.play()
	player.finished.connect(player.queue_free)

#------------------------------------------------------------------------------|
## A PointLight2D in the spell color that fades out and frees itself.
func _flash_light(world: Node, at: Vector2, energy: float, texture_scale: float, duration: float) -> void:
	var light := PointLight2D.new()
	light.texture = load(LIGHT_TEXTURE_PATH)
	light.texture_scale = texture_scale
	light.color = color
	light.energy = energy
	world.add_child(light)
	light.global_position = at
	var tween := light.create_tween()
	tween.tween_property(light, "energy", 0.0, duration).set_ease(Tween.EASE_IN)
	tween.tween_callback(light.queue_free)

## light.png is 512px with a soft edge: scale so the glow a bit exceeds the area.
static func _light_scale_for(shape: SpellShape) -> float:
	var reach := 24.0
	if shape is ShapeCircle:
		reach = (shape as ShapeCircle).radius
	elif shape is ShapeCone:
		reach = (shape as ShapeCone).radius
	elif shape is ShapeLine:
		reach = (shape as ShapeLine).length * 0.5
	return clampf(reach * 2.6 / 512.0, 0.12, 0.8)

#------------------------------------------------------------------------------|
func _spawn_sparks(world: Node, at: Vector2) -> void:
	var sparks := CPUParticles2D.new()
	sparks.texture = load(SPARK_TEXTURE_PATH)
	sparks.material = SpellFX.material_for(color)
	sparks.one_shot = true
	sparks.explosiveness = 1.0
	sparks.amount = impact_sparks
	sparks.lifetime = 0.45
	sparks.direction = Vector2.UP
	sparks.spread = 180.0
	sparks.gravity = Vector2(0, 160)
	sparks.initial_velocity_min = 40.0
	sparks.initial_velocity_max = 110.0
	sparks.damping_min = 60.0
	sparks.damping_max = 120.0
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(1, 1, 1, 0))
	sparks.color_ramp = fade
	sparks.z_index = 20
	world.add_child(sparks)
	sparks.global_position = at
	sparks.finished.connect(sparks.queue_free)
	sparks.emitting = true
