shader_type canvas_item;
// Unshaded: spell FX glow in the dark dungeon (ignores CanvasModulate / lights).
render_mode unshaded;

// Colors a grayscale FX sprite (Assets/Sprites/Spells/FX) with one spell
// color: the pixel's gray level picks a shade on a ramp of
// outline -> shadow -> base -> light -> hot core.
// The gray levels match tools/spell_fx_gen/generate_spell_assets.py:
// 0.12 outline, 0.35 shadow, 0.6 base, 0.85 light, 1.0 hot.

uniform vec4 tint : source_color = vec4(1.0);

vec3 ramp(float l, vec3 c) {
	vec3 outline_col = c * 0.2;
	vec3 shadow_col = c * 0.5;
	vec3 light_col = mix(c, vec3(1.0), 0.45);
	vec3 hot_col = mix(c, vec3(1.0), 0.85);
	if (l < 0.35) return mix(outline_col, shadow_col, clamp((l - 0.12) / 0.23, 0.0, 1.0));
	if (l < 0.6) return mix(shadow_col, c, (l - 0.35) / 0.25);
	if (l < 0.85) return mix(c, light_col, (l - 0.6) / 0.25);
	return mix(light_col, hot_col, (l - 0.85) / 0.15);
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	// COLOR.a carries the texture alpha times vertex / particle alpha, so
	// particle color ramps and modulate fades still work.
	COLOR = vec4(ramp(tex.r, tint.rgb), COLOR.a * tint.a);
}
