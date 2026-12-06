shader_type canvas_item;
// Fills the screen beyond the garden picture (tall phones, the menu bands):
// the picture's own outer rows mirrored back and forth, softened towards
// their average colour, so neither a flat bar nor an upside-down wall shows.
uniform sampler2D art : filter_linear;
uniform vec2 art_size;        // px
uniform float edge_y;         // the picture row at the seam (px)
uniform float dir;            // -1: rows go up from the seam (area above), 1: down
uniform float depth = 56.0;   // outer picture rows used (clear of the wall)
uniform float height_px;      // this rect's height
uniform vec4 flat_color : source_color;
uniform float above = 1.0;    // 1: this rect is above the picture
// How far the rows soften into the average colour (0.45: still patterned;
// 1: plain colour after `fade_len` x depth px, for skies and open water).
uniform float fade_to = 0.45;
uniform float fade_len = 3.0;

void fragment() {
	float d = (above > 0.5 ? (1.0 - UV.y) : UV.y) * height_px;   // px from the seam
	// Mirrored back and forth over the outer `depth` rows (no wall in them),
	// softened towards their average colour further out.
	float t = mod(d, 2.0 * depth);
	float row = edge_y - dir * (t < depth ? t : 2.0 * depth - t);
	vec4 c = texture(art, vec2(UV.x, (row + 0.5) / art_size.y));
	COLOR = vec4(mix(c.rgb, flat_color.rgb, fade_to * smoothstep(0.0, fade_len * depth, d)), 1.0);
}
