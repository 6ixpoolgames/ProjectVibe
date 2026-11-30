float mvfx_hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec2 mvfx_hash22(vec2 p) {
	float n = mvfx_hash21(p);
	return vec2(n, mvfx_hash21(p + n + 17.17));
}

float mvfx_vnoise(vec2 p, vec2 period, float seed) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	vec2 s = vec2(seed * 13.7, seed * 7.3);
	float a = mvfx_hash21(mod(i, period) + s);
	float b = mvfx_hash21(mod(i + vec2(1.0, 0.0), period) + s);
	float c = mvfx_hash21(mod(i + vec2(0.0, 1.0), period) + s);
	float d = mvfx_hash21(mod(i + vec2(1.0, 1.0), period) + s);
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float mvfx_noise(vec2 uv, vec2 scale, vec2 offset, float octaves, float seed) {
	vec2 period = max(round(scale), vec2(1.0));
	vec2 p = uv * scale + offset;
	float sum = 0.0;
	float amp = 0.5;
	float norm = 0.0;
	for (int i = 0; i < 5; i++) {
		if (float(i) >= octaves) {
			break;
		}
		sum += amp * mvfx_vnoise(p, period, seed + float(i) * 3.1);
		norm += amp;
		p *= 2.0;
		period *= 2.0;
		amp *= 0.5;
	}
	return sum / max(norm, 0.0001);
}

float mvfx_voronoi(vec2 uv, vec2 scale, vec2 offset, float jitter, float seed) {
	vec2 period = max(round(scale), vec2(1.0));
	vec2 p = uv * scale + offset;
	vec2 i = floor(p);
	vec2 f = fract(p);
	float md = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = mvfx_hash22(mod(i + g, period) + seed * 7.0) * jitter + 0.5 * (1.0 - jitter);
			vec2 r = g + o - f;
			md = min(md, dot(r, r));
		}
	}
	return clamp(sqrt(md), 0.0, 1.0);
}

vec2 mvfx_scroll(vec2 uv, vec2 scale, vec2 speed, float time) {
	return uv * scale + speed * time;
}

vec2 mvfx_uv_transform(vec2 uv, vec2 scale, vec2 offset, float degrees, vec2 pivot) {
	float a = radians(degrees);
	float c = cos(a);
	float s = sin(a);
	vec2 d = (uv - pivot) * scale;
	return vec2(d.x * c - d.y * s, d.x * s + d.y * c) + pivot + offset;
}

vec2 mvfx_polar(vec2 uv, vec2 center, float radial_scale, float angular_scale) {
	vec2 d = uv - center;
	float r = length(d) * 2.0 * radial_scale;
	float a = atan(d.y, d.x) / 6.28318530718 + 0.5;
	return vec2(a * angular_scale, r);
}

vec2 mvfx_distort(vec2 uv, vec2 by, float amount) {
	return uv + (by - 0.5) * amount;
}

float mvfx_erode(float v, float amount, float softness) {
	float s = max(softness, 0.001);
	return smoothstep(amount, amount + s, v);
}

float mvfx_mask(float x, float start, float end, float feather_start, float feather_end) {
	float a = smoothstep(start, start + max(feather_start, 0.0001), x);
	float b = 1.0 - smoothstep(end - max(feather_end, 0.0001), end, x);
	return a * b;
}

float mvfx_fill(float d, float softness) {
	float s = max(softness, 0.001);
	return 1.0 - smoothstep(-s, s, d);
}

float mvfx_shape(vec2 uv, float kind, float radius, float thickness, float softness, float points, vec2 offset, float seed) {
	vec2 p = (uv - 0.5) * 2.0;
	float r = length(p);
	if (kind < 0.5) {
		return mvfx_fill(r - radius, softness);
	} else if (kind < 1.5) {
		return mvfx_fill(abs(r - radius) - thickness * 0.5, softness);
	} else if (kind < 2.5) {
		float outer = r - radius;
		float cut = length(p - offset * radius) - radius;
		return mvfx_fill(max(outer, -cut), softness);
	} else if (kind < 3.5) {
		float half_sector = 3.14159265359 / max(points, 2.0);
		float a = atan(p.y, p.x) + 1.57079632679;
		float b = abs(a - 2.0 * half_sector * floor(a / (2.0 * half_sector) + 0.5));
		vec2 q = r * vec2(cos(b), sin(b));
		vec2 valley = radius * thickness * vec2(cos(half_sector), sin(half_sector));
		vec2 edge = vec2(valley.y, radius - valley.x);
		return mvfx_fill(dot(q - vec2(radius, 0.0), edge / max(length(edge), 0.0001)), softness);
	} else if (kind < 4.5) {
		float d = abs(p.x) / max(radius, 0.0001) + abs(p.y) / max(radius * thickness, 0.0001) - 1.0;
		return mvfx_fill(d * radius * min(thickness, 1.0), softness);
	} else if (kind < 5.5) {
		vec2 q = abs(p) - vec2(radius, radius * thickness);
		return mvfx_fill(max(q.x, q.y), softness);
	} else if (kind < 6.5) {
		float along = 1.0 - smoothstep(0.0, max(radius, 0.0001), abs(p.x));
		float h = max(thickness * 0.1, 0.0001);
		float fade = 1.0 - smoothstep(0.45, 1.0, abs(p.y));
		return clamp(along * along * h / (abs(p.y) + h), 0.0, 1.0) * fade;
	} else if (kind < 7.5) {
		float a = atan(p.y, p.x) / 6.28318530718 + 0.5;
		float cell = floor(a * points);
		float v = fract(a * points);
		float h = mvfx_hash21(vec2(cell, seed + 3.0));
		float w = clamp(thickness, 0.01, 1.0) * (0.4 + 0.6 * h);
		float across = 1.0 - smoothstep(w * 0.5 - softness, w * 0.5 + softness + 0.0001, abs(v - 0.5));
		float reach = radius * (0.55 + 0.45 * mvfx_hash21(vec2(cell, seed + 9.0)));
		float inner = reach * 0.25 * h;
		return across * smoothstep(inner, inner + 0.08, r) * (1.0 - smoothstep(reach - 0.12, reach, r));
	}
	return pow(clamp(1.0 - r / max(radius, 0.0001), 0.0, 1.0), 1.0 + thickness * 4.0);
}

vec4 mvfx_flipbook(sampler2D tex, vec2 uv, vec2 tiles, float frames, float frame, float wrap, float blend) {
	float n = max(floor(frames), 1.0);
	vec2 grid = max(floor(tiles), vec2(1.0));
	float f = wrap > 0.5 ? frame - n * floor(frame / n) : clamp(frame, 0.0, n - 1.0);
	float f0 = floor(f);
	float f1 = f0 + 1.0;
	f1 = wrap > 0.5 ? f1 - n * floor(f1 / n) : min(f1, n - 1.0);
	vec2 q = clamp(uv, vec2(0.0), vec2(1.0));
	vec2 c0 = vec2(f0 - grid.x * floor(f0 / grid.x), floor(f0 / grid.x));
	vec2 c1 = vec2(f1 - grid.x * floor(f1 / grid.x), floor(f1 / grid.x));
	vec4 a = texture(tex, (c0 + q) / grid);
	vec4 b = texture(tex, (c1 + q) / grid);
	return mix(a, b, (f - f0) * step(0.5, blend));
}

float mvfx_depth_fade(float scene_depth, float surface_depth, float distance, float near) {
	float soft = distance > 0.0 ? clamp((scene_depth - surface_depth) / distance, 0.0, 1.0) : 1.0;
	float cam = near > 0.0 ? clamp(surface_depth / near, 0.0, 1.0) : 1.0;
	return soft * soft * (3.0 - 2.0 * soft) * cam;
}

float mvfx_decal_mask(vec3 local, float facing, float fade, float normal_fade) {
	vec3 a = abs(local);
	if (a.x > 0.5 || a.y > 0.5 || a.z > 0.5) {
		return 0.0;
	}
	float height = 1.0 - smoothstep(0.5 - max(fade, 0.0001) * 0.5, 0.5, a.y);
	float tilt = smoothstep(normal_fade - 0.2, normal_fade, abs(facing));
	return height * tilt;
}

float mvfx_fresnel(float n_dot_v, float power) {
	return pow(clamp(1.0 - abs(n_dot_v), 0.0, 1.0), power);
}

float mvfx_fresnel_2d(vec2 uv, float power) {
	return pow(clamp(length(uv - 0.5) * 2.0, 0.0, 1.0), power);
}

float mvfx_remap(float v, vec2 from, vec2 to, float power, float clamped) {
	float t = (v - from.x) / (from.y - from.x + 0.000001);
	t = mix(t, clamp(t, 0.0, 1.0), clamped);
	t = pow(max(t, 0.0), power);
	return mix(to.x, to.y, t);
}

float mvfx_posterize(float v, float steps) {
	return clamp(floor(v * steps) / max(steps - 1.0, 1.0), 0.0, 1.0);
}

float mvfx_math(float op, float a, float b) {
	if (op < 0.5) {
		return a * b;
	} else if (op < 1.5) {
		return a + b;
	} else if (op < 2.5) {
		return a - b;
	} else if (op < 3.5) {
		return min(a, b);
	} else if (op < 4.5) {
		return max(a, b);
	} else if (op < 5.5) {
		return pow(max(a, 0.0), b);
	}
	return 1.0 - (1.0 - a) * (1.0 - b);
}

float mvfx_mix(float a, float b, float t) {
	return mix(a, b, clamp(t, 0.0, 1.0));
}

vec4 mvfx_mix4(vec4 a, vec4 b, float t) {
	return mix(a, b, clamp(t, 0.0, 1.0));
}

float mvfx_luma(vec4 c) {
	return dot(c.rgb, vec3(0.2126, 0.7152, 0.0722));
}

float mvfx_alpha_steps(float a, float steps) {
	return steps < 1.5 ? a : clamp(floor(a * steps + 0.5) / steps, 0.0, 1.0);
}

float mvfx_scanlines(float a, float y_pixels, float amount) {
	return a * mix(1.0, 0.55 + 0.45 * step(0.5, fract(y_pixels * 0.25)), amount);
}

float mvfx_bayer2(vec2 p) {
	p = floor(p);
	return fract(p.x * 0.5 + p.y * p.y * 0.75);
}

float mvfx_bayer4(vec2 p) {
	vec2 q = mod(floor(p), 4.0);
	return mvfx_bayer2(q * 0.5) * 0.25 + mvfx_bayer2(q) + 0.03125;
}

vec2 mvfx_pixelate(vec2 uv, vec2 duv_dx, vec2 duv_dy, vec2 frag, float size) {
	vec2 d = (floor(frag / size) + 0.5) * size - frag;
	return uv + duv_dx * d.x + duv_dy * d.y;
}

vec2 mvfx_pixel_frag(vec2 frag, float size) {
	return (floor(frag / size) + 0.5) * size;
}

vec2 mvfx_glitch(vec2 uv, vec2 duv_dx, vec2 frag, float time, float rate, float band, float amount, float strength) {
	float b = floor(frag.y / band);
	float q = floor(time * rate);
	float on = step(1.0 - amount, mvfx_hash21(vec2(b, q)));
	float shift = (mvfx_hash21(vec2(b, q + 17.0)) - 0.5) * 2.0 * strength * on;
	return uv + duv_dx * shift;
}

vec4 mvfx_outline(vec4 c, float threshold, float width, vec4 ink, float aa) {
	float e = max(aa * 0.5, 0.0001);
	float fill = smoothstep(threshold - e, threshold + e, c.a);
	float lo = max(threshold - width, 0.002);
	float body = smoothstep(lo - e, lo + e, c.a);
	float rim = clamp((body - fill) / max(body, 0.0001), 0.0, 1.0);
	return vec4(mix(c.rgb, ink.rgb, rim), body * mix(1.0, ink.a, rim));
}

vec4 mvfx_outline_px(vec4 c, float cov, float around, float threshold, vec4 ink, float fade, float aa_cov, float aa_around) {
	float e = max(aa_cov * 0.5, 0.001);
	float inside = smoothstep(threshold - e, threshold + e, cov);
	float en = max(aa_around * 0.5, 0.001);
	float rim = smoothstep(threshold - en, threshold + en, around) * (1.0 - inside) * ink.a;
	float f = max(fade, 0.0001);
	float shape = clamp(c.a / f, 0.0, 1.0);
	float a = shape + rim * (1.0 - shape);
	vec3 rgb = (c.rgb * shape + ink.rgb * rim * (1.0 - shape)) / max(a, 0.0001);
	return vec4(rgb, a * fade);
}

float mvfx_halftone(float a, vec2 frag, float cell, float angle, float amount) {
	float r = radians(angle);
	vec2 f = frag / cell;
	vec2 g = vec2(f.x * cos(r) - f.y * sin(r), f.x * sin(r) + f.y * cos(r));
	float rad = 0.7071 * sqrt(clamp(a, 0.0, 1.0));
	float aa = 1.0 / cell;
	float dots = (1.0 - smoothstep(rad - aa, rad + aa, length(fract(g) - 0.5))) * step(0.002, a);
	return mix(a, dots, amount);
}

vec4 mvfx_dither(vec4 c, vec2 frag, float levels, float size, float strength, float on_alpha, float on_color) {
	float b = mix(0.5, mvfx_bayer4(frag / size), strength);
	float n = max(levels - 1.0, 1.0);
	vec3 g = pow(max(c.rgb, vec3(0.0)), vec3(1.0 / 2.2));
	vec3 rgb = pow(max(floor(g * n + b) / n, vec3(0.0)), vec3(2.2));
	float a = clamp(floor(c.a * n + b) / n, 0.0, 1.0);
	return vec4(mix(c.rgb, rgb, on_color), mix(c.a, a, on_alpha));
}

vec4 mvfx_chroma_split(vec4 c, vec4 red, vec4 blue) {
	vec3 lit = vec3(red.r * red.a, c.g * c.a, blue.b * blue.a);
	float a = clamp(max(max(red.a, blue.a), c.a), 0.0, 1.0);
	return vec4(lit / max(a, 0.0001), a);
}

vec4 mvfx_edge_darken(vec4 c, float amount) {
	float a = clamp(c.a, 0.0, 1.0);
	return vec4(max(c.rgb * (1.0 - amount * 4.0 * a * (1.0 - a)), vec3(0.0)), c.a);
}

float mvfx_grain(float a, vec2 frag, float scale, float amount, float seed) {
	float n = mvfx_vnoise(frag / scale, vec2(65536.0), seed) * 0.6 + mvfx_vnoise(frag / (scale * 3.7), vec2(65536.0), seed + 5.0) * 0.4;
	return a * (1.0 - amount * (1.0 - smoothstep(0.25, 0.75, n)));
}

float mvfx_scan(float a, float y, float amount, float spacing, float offset) {
	return a * mix(1.0, 0.55 + 0.45 * step(0.5, fract((y + offset) / spacing)), amount);
}

vec4 mvfx_snap_clip(vec4 pos, vec2 viewport, float size) {
	vec2 px = (pos.xy / pos.w * 0.5 + 0.5) * viewport;
	px = floor(px / size + 0.5) * size;
	return vec4((px / viewport * 2.0 - 1.0) * pos.w, pos.z, pos.w);
}

vec2 mvfx_snap_2d(vec2 p, float size) {
	return floor(p / size + 0.5) * size;
}
