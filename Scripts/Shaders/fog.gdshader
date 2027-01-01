shader_type canvas_item;

// Noise texture
uniform sampler2D noise_texture: repeat_enable, filter_nearest;
// Fog density
uniform float density: hint_range(0.0, 1.0) = 0.3;
// Fog speed
uniform vec2 speed = vec2(0.01, 0.01);
// Sample the noise by position instead of UV, so the fog can be split into
// several rects that still form one seamless layer (dungeon_atmosphere.gd).
uniform bool world_uv = false;
uniform vec2 world_uv_size = vec2(640.0, 360.0);

varying vec2 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	// Make the fog slowly move
	vec2 base_uv = world_uv ? world_pos / world_uv_size : UV;
	vec2 uv = base_uv + speed * TIME;
	// Sample the noise texture
	float noise = texture(noise_texture, uv).r;
	// Convert the noise from the (0.0, 1.0) range to the (-1.0, 1.0) range
	// and clamp it between 0.0 and 1.0 again
	float fog = clamp(noise * 3.5 - 1.0, 0.0, 2.0);
	// Apply the fog effect
	COLOR.a *= fog * density;
}

void light() {
// Where PointLight2D shines, make fog brighter AND more opaque
	float boost = LIGHT_COLOR.a * LIGHT_ENERGY * 3.0;
	LIGHT = vec4(LIGHT_COLOR.rgb, COLOR.a * boost);
}