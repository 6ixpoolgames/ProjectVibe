shader_type canvas_item;
render_mode unshaded;

uniform sampler2D u_screen : hint_screen_texture, repeat_disable, filter_linear;
uniform float u_mode = 0.0;
uniform float u_amount = 1.0;
uniform vec4 u_color = vec4(1.0);
uniform vec4 u_color_dark = vec4(0.0, 0.0, 0.0, 1.0);
uniform float u_threshold = 0.35;
uniform float u_lines = 0.0;
uniform float u_offset = 0.012;
uniform vec2 u_center = vec2(0.5);
uniform float u_aspect = 1.7778;
uniform float u_seed = 0.0;

float flash_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float speed_lines(vec2 uv) {
	vec2 d = (uv - u_center) * vec2(u_aspect, 1.0);
	float r = length(d);
	float a = atan(d.y, d.x) / 6.28318530718 + 0.5;
	float cells = 90.0;
	float cell = floor(a * cells);
	float v = fract(a * cells);
	float h = flash_hash(vec2(cell, u_seed + 1.0));
	float on = step(0.55, h);
	float width = 0.25 + 0.6 * flash_hash(vec2(cell, u_seed + 5.0));
	float across = 1.0 - smoothstep(width * 0.5 - 0.05, width * 0.5, abs(v - 0.5));
	float start = 0.12 + 0.3 * flash_hash(vec2(cell, u_seed + 9.0));
	return on * across * smoothstep(start, start + 0.25, r);
}

void fragment() {
	vec3 scr = texture(u_screen, SCREEN_UV).rgb;
	vec3 result = scr;
	if (u_mode < 0.5) {
		result = mix(scr, u_color.rgb, u_amount);
	} else if (u_mode < 1.5) {
		result = mix(scr, vec3(1.0) - clamp(scr, 0.0, 1.0), u_amount);
	} else if (u_mode < 2.5) {
		float l = dot(clamp(scr, 0.0, 4.0), vec3(0.2126, 0.7152, 0.0722));
		float t = smoothstep(u_threshold - 0.02, u_threshold + 0.02, l);
		float lines = speed_lines(SCREEN_UV) * u_lines;
		vec3 two = mix(u_color_dark.rgb, u_color.rgb, max(t, lines));
		result = mix(scr, two, u_amount);
	} else if (u_mode < 3.5) {
		vec2 dir = SCREEN_UV - u_center;
		float k = u_offset * u_amount;
		result = vec3(texture(u_screen, SCREEN_UV + dir * k).r, scr.g, texture(u_screen, SCREEN_UV - dir * k).b);
	} else {
		result = mix(scr, u_color_dark.rgb, u_amount);
	}
	COLOR = vec4(result, 1.0);
}
