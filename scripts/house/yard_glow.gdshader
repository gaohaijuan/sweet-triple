shader_type canvas_item;
// The picked garden area's glow (yard.gd _highlight): the area's own picture
// brightens inside its outline only, fading in over the outline's last
// ~28 px, so no step shows where the picture meets the paths and walls
// (producer 2026-12-02: a faint dark line ran along the old picture edge).
uniform sampler2D glow_mask : filter_linear;
uniform float glow = 0.0;
uniform vec3 peak = vec3(1.22, 1.18, 1.08);

void fragment() {
	float m = texture(glow_mask, UV).r * glow;
	COLOR.rgb *= mix(vec3(1.0), peak, m);
}
