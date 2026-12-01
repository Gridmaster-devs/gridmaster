shader_type canvas_item;
// Dark gradient with a faint grid that fades out towards the edges of the screen.
// Used behind the menus and the game map.

uniform vec4 top_color : source_color = vec4(0.07, 0.09, 0.13, 1.0);
uniform vec4 bottom_color : source_color = vec4(0.02, 0.025, 0.04, 1.0);
uniform vec4 line_color : source_color = vec4(0.45, 0.6, 1.0, 0.09);
uniform float cell_size = 64.0;

void fragment() {
	vec4 base = mix(top_color, bottom_color, UV.y);
	vec2 to_line = abs(fract(FRAGCOORD.xy / cell_size - 0.5) - 0.5) * cell_size;
	float line = 1.0 - smoothstep(0.0, 1.2, min(to_line.x, to_line.y));
	float fade = 1.0 - smoothstep(0.15, 0.75, distance(UV, vec2(0.5, 0.45)));
	vec3 color = mix(base.rgb, line_color.rgb, line * line_color.a * fade * 4.0);
	color *= 1.0 - 0.35 * smoothstep(0.4, 0.95, distance(UV, vec2(0.5)));
	COLOR = vec4(color, 1.0);
}
