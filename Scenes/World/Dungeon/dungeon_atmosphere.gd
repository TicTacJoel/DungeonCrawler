class_name DungeonAtmosphere
extends RefCounted

## Darkness, fog, floating dust and god rays for a generated floor (built
## from the setup in the old level_01 example). Everything here is purely
## local visuals; nothing is networked.

const FOG_SHADER := preload("res://Scripts/Shaders/fog.gdshader")
const GOD_RAY_SCENE := preload("res://Scenes/Objects/god_ray.tscn")

## Per biome: ambient darkness (CanvasModulate), fog density, torch light color.
const AMBIENT := {
	DungeonTiles.Biome.GRASS: Color(0.34, 0.42, 0.5),
	DungeonTiles.Biome.SAND: Color(0.48, 0.4, 0.36),
	DungeonTiles.Biome.STONE: Color(0.3, 0.34, 0.5),
}
const FOG_DENSITY := {
	DungeonTiles.Biome.GRASS: 0.22,
	DungeonTiles.Biome.SAND: 0.18,
	DungeonTiles.Biome.STONE: 0.3,
}
const TORCH_COLOR := {
	DungeonTiles.Biome.GRASS: Color(1.0, 0.75, 0.35),
	DungeonTiles.Biome.SAND: Color(1.0, 0.55, 0.2),
	DungeonTiles.Biome.STONE: Color(0.55, 0.7, 1.0),
}

const VIEW_SIZE := Vector2(640, 360)
## The fog is drawn as a grid of pieces: Godot applies at most 16 lights to
## one drawn item, and one screen-sized fog rect would drop lights.
const FOG_PIECES := Vector2i(8, 6)

#------------------------------------------------------------------------------|
## `bounds`: world rect of everything that was painted.
static func build(parent: Node2D, biome: DungeonTiles.Biome, bounds: Rect2) -> Node2D:
	var root := Node2D.new()
	root.name = "Atmosphere"
	parent.add_child(root)

	# Black behind the map, so nothing outside the void tiles shows the
	# default gray clear color.
	var backdrop := ColorRect.new()
	backdrop.color = Color.BLACK
	backdrop.position = bounds.position - VIEW_SIZE
	backdrop.size = bounds.size + VIEW_SIZE * 2.0
	backdrop.z_index = -30
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.light_mask = 0 # black anyway; don't spend light slots on it
	root.add_child(backdrop)

	var darkness := CanvasModulate.new()
	darkness.color = AMBIENT[biome]
	root.add_child(darkness)

	root.add_child(_make_fog(FOG_DENSITY[biome]))
	return root

static func _make_fog(density: float) -> Parallax2D:
	# Screen-sized fog that repeats over the whole world and drifts slowly.
	# Its light() function makes lights (torches, spells) glow in it.
	var parallax := Parallax2D.new()
	parallax.name = "Fog"
	parallax.z_index = 11
	parallax.repeat_size = VIEW_SIZE

	var noise := FastNoiseLite.new()
	var noise_texture := NoiseTexture2D.new()
	noise_texture.width = int(VIEW_SIZE.x)
	noise_texture.height = int(VIEW_SIZE.y)
	noise_texture.seamless = true
	noise_texture.noise = noise

	var material := ShaderMaterial.new()
	material.shader = FOG_SHADER
	material.set_shader_parameter("noise_texture", noise_texture)
	material.set_shader_parameter("density", density)
	material.set_shader_parameter("speed", Vector2(0.01, 0.01))
	# Pieces sample the noise by position, so together they look like one rect.
	material.set_shader_parameter("world_uv", true)
	material.set_shader_parameter("world_uv_size", VIEW_SIZE)

	var piece_size := VIEW_SIZE / Vector2(FOG_PIECES)
	for y in FOG_PIECES.y:
		for x in FOG_PIECES.x:
			var rect := ColorRect.new()
			rect.material = material
			rect.position = piece_size * Vector2(x, y)
			rect.size = piece_size
			rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			parallax.add_child(rect)
	return parallax

#------------------------------------------------------------------------------|
## Floating dust over a room (like the example's GPUParticles2D).
static func add_dust(parent: Node2D, room_rect: Rect2) -> void:
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.0))
	curve.add_point(Vector2(0.22, 1.0))
	curve.add_point(Vector2(0.77, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	var curve_texture := CurveTexture.new()
	curve_texture.curve = curve

	var process := ParticleProcessMaterial.new()
	process.particle_flag_disable_z = true
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(room_rect.size.x * 0.5, room_rect.size.y * 0.5, 1)
	process.direction = Vector3(1, -1, 0)
	process.initial_velocity_min = 4.0
	process.initial_velocity_max = 10.0
	process.gravity = Vector3.ZERO
	process.damping_min = 1.0
	process.damping_max = 3.0
	process.scale_min = 0.5
	process.scale_max = 0.8
	process.scale_curve = curve_texture

	var dust := GPUParticles2D.new()
	dust.name = "Dust"
	dust.position = room_rect.get_center()
	dust.amount = clampi(int(room_rect.get_area() / 900.0), 16, 220)
	dust.lifetime = 5.0
	dust.preprocess = 5.0
	dust.process_material = process
	dust.visibility_rect = Rect2(-room_rect.size * 0.5, room_rect.size)
	parent.add_child(dust)

## A god ray shining down from the north wall, its top at `top_left`.
static func add_god_ray(parent: Node2D, top_left: Vector2) -> void:
	var ray := GOD_RAY_SCENE.instantiate()
	ray.position = top_left
	parent.add_child(ray)
