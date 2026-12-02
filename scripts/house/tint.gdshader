shader_type canvas_item;
// Recolours an item's main material: pixels near `ref` in hue (and colourful
// enough) take the hue of `target`, with saturation and brightness scaled by
// target/ref, so shading and highlights stay. Other parts keep their colour.
uniform bool enabled = false;
uniform bool texture_in_color = false;
uniform vec4 ref = vec4(0.94, 0.42, 0.62, 1.0);
uniform vec4 target = vec4(0.94, 0.42, 0.62, 1.0);
// The palette colour the art already wears: target/tone sets how much
// paler, deeper or darker the new colour is, so pale walls stay pale.
// Colours stay in the same sRGB space as the 2D texture (no source_color
// hint, which would hand the shader linear, over-saturated values).
uniform vec4 tone = vec4(0.94, 0.42, 0.62, 1.0);
uniform float hue_range = 0.075;
// Pale patterns are barely colourful; they lower the colourfulness floor.
uniform float min_sat = 0.08;

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-10)), d / (q.x + 1e-10), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

// A piece can lean along a wall or lie along the floor: its corners are
// mapped through bend_x / bend_y / bend_o (identity by default).
uniform vec2 bend_x = vec2(1.0, 0.0);
uniform vec2 bend_y = vec2(0.0, 1.0);
uniform vec2 bend_o = vec2(0.0, 0.0);

void vertex() {
	VERTEX = bend_x * VERTEX.x + bend_y * VERTEX.y + bend_o;
}

void fragment() {
	// In a canvas_item fragment COLOR already holds texture x modulate; the
	// living room was drawn (and approved) with the texture applied twice,
	// so only places that opt in (Candy Beach) read it once, as painted.
	vec4 c = texture_in_color ? COLOR : texture(TEXTURE, UV) * COLOR;
	if (enabled) {
		vec3 h = rgb2hsv(c.rgb);
		vec3 r = rgb2hsv(ref.rgb);
		vec3 t = rgb2hsv(target.rgb);
		vec3 o = rgb2hsv(tone.rgb);
		float dh = abs(h.x - r.x);
		dh = min(dh, 1.0 - dh);
		float w = (1.0 - smoothstep(hue_range * 0.6, hue_range, dh)) * smoothstep(min_sat, min_sat + 0.12, h.y);
		vec3 n = vec3(t.x, clamp(h.y * t.y / max(o.y, 0.05), 0.0, 1.0), clamp(h.z * t.z / max(o.z, 0.05), 0.0, 1.0));
		c.rgb = mix(c.rgb, hsv2rgb(n), w);
	}
	COLOR = c;
}
