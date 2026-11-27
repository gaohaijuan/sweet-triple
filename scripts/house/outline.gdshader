shader_type canvas_item;
// Glow ring around a sprite's painted pixels, for the picked piece in the
// candy house: drawn by a copy of the sprite laid over it, so the piece's own
// recolour material stays untouched. A white line hugs the edge and a warm
// gold band sits outside it.

uniform vec4 glow_color : source_color = vec4(1.0, 0.78, 0.18, 1.0);
uniform vec4 edge_color : source_color = vec4(1.0, 1.0, 0.92, 1.0);
uniform float width = 10.0;   // gold band width in texture pixels

// A piece can lean along a wall or lie along the floor: its corners are
// mapped through bend_x / bend_y / bend_o (identity by default).
uniform vec2 bend_x = vec2(1.0, 0.0);
uniform vec2 bend_y = vec2(0.0, 1.0);
uniform vec2 bend_o = vec2(0.0, 0.0);

void vertex() {
	VERTEX = bend_x * VERTEX.x + bend_y * VERTEX.y + bend_o;
}

// Soft painted floor shadows (faint alpha under a piece) are not part of
// its outline; only the solid body is ringed.
float solid(float a) {
	return smoothstep(0.4, 0.7, a);
}

float reach(sampler2D tex, vec2 uv, vec2 px, float w) {
	float m = 0.0;
	for (int i = 0; i < 16; i++) {
		float ang = float(i) * 6.2831853 / 16.0;
		vec2 dir = vec2(cos(ang), sin(ang)) * px;
		m = max(m, solid(texture(tex, uv + dir * w).a));
		m = max(m, solid(texture(tex, uv + dir * w * 0.5).a));
	}
	return m;
}

void fragment() {
	float a = solid(texture(TEXTURE, UV).a);
	float outer = clamp(reach(TEXTURE, UV, TEXTURE_PIXEL_SIZE, width) - a, 0.0, 1.0);
	float inner = clamp(reach(TEXTURE, UV, TEXTURE_PIXEL_SIZE, width * 0.35) - a, 0.0, 1.0);
	vec3 c = mix(glow_color.rgb, edge_color.rgb, inner);
	COLOR = vec4(c, outer);
}
