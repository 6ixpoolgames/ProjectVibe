extends "layers.gd".Base

const Values := preload("values.gd")
const Compiler := preload("shader_compiler.gd")
const Binding := preload("material_binding.gd")
const Style := preload("style.gd")
const Meshes := preload("meshes.gd")
const AnchorPath := preload("anchor_path.gd")

const SHAPES := ["dot", "spark", "diamond", "ring", "smoke", "texture"]
const EMIT_SHAPES := ["point", "sphere", "ring", "box", "volume", "anchor"]
const ORIENTS := ["camera", "velocity", "flat", "tumble"]
const ON_GROUND := ["die", "stick", "bounce"]
const MAX_CHILD_INSTANCES := 16000

const PARAMS := [
	["count", "float", "1.0"],
	["seed", "float", "1.0"],
	["instance_seed", "float", "0.0"],
	["continuous", "float", "0.0"],
	["prewarm", "float", "0.0"],
	["window", "float", "0.0"],
	["lifetime", "vec2", "vec2(0.3, 0.6)"],
	["speed", "vec2", "vec2(2.0, 5.0)"],
	["dir", "vec3", "vec3(0.0, 1.0, 0.0)"],
	["spread", "float", "1.0"],
	["radial", "float", "0.0"],
	["gravity", "vec3", "vec3(0.0)"],
	["drag", "float", "0.0"],
	["emit_shape", "float", "0.0"],
	["emit_size", "vec3", "vec3(0.0)"],
	["emit_angle", "float", "360.0"],
	["emit_sweep", "float", "0.0"],
	["turbulence", "float", "0.0"],
	["planar", "float", "0.0", "flat"],
	["origin", "vec3", "vec3(0.0)"],
	["ground", "vec4", "vec4(0.0)"],
	["on_ground", "float", "0.0"],
	["bounce", "float", "0.4"],
	["friction", "float", "0.3"],
	["orbit", "vec2", "vec2(0.0)"],
	["orbit_axis", "vec3", "vec3(0.0, 1.0, 0.0)"],
	["attract", "float", "0.0"],
	["attract_to", "vec3", "vec3(0.0)"],
	["attract_power", "float", "2.0"],
	["sway", "float", "0.0"],
	["sway_rate", "vec2", "vec2(0.5, 1.2)"],
	["volume", "float", "0.0"],
	["wrap", "vec3", "vec3(0.0)"],
	["follow", "float", "1.0"],
	["ahead", "float", "0.0"],
	["fade", "float", "0.15"],
	["margin", "float", "0.0"],
]

const STRUCT_EXTRA := """	vec3 box;
	vec3 launch;
	vec3 spot;
	vec3 cam;
	vec3 cam_fwd;
"""

const UNIFORMS := """
uniform float u_t;
uniform vec2 u_size = vec2(0.05, 0.12);
uniform float u_stretch = 0.0;
uniform vec2 u_spin = vec2(0.0);
uniform float u_random_rot = 0.0;
uniform float u_flicker = 0.0;
uniform float u_shape = 0.0;
uniform float u_emission = 1.0;
uniform float u_opacity = 1.0;
uniform float u_edge_soft = 1.0;
uniform float u_alpha_steps = 0.0;
uniform float u_scanlines = 0.0;
uniform float u_to_srgb = 0.0;
uniform float u_orient = 0.0;
uniform vec2 u_aspect = vec2(1.0);
uniform float u_mesh = 0.0;
uniform vec3 u_extent = vec3(0.5, 0.5, 0.0);
uniform float u_shade = 0.0;
uniform float u_color_random = 0.0;
uniform vec2 u_tiles = vec2(1.0);
uniform float u_frames = 0.0;
uniform float u_fps = 0.0;
uniform float u_random_frame = 0.0;
uniform float u_ribbon = 0.0;
uniform float u_per = 1.0;
uniform float u_gens = 1.0;
uniform float u_spawn_on = 0.0;
uniform float u_inherit = 0.0;
uniform mat4 u_child_xform = mat4(1.0);
uniform float u_anchor = 0.0;
uniform vec2 u_emit_along = vec2(0.0, 1.0);
uniform vec4 u_anchor_grid = vec4(4.0, 240.0, 0.0, 1.0);
uniform mat4 u_anchor_baked = mat4(1.0);
uniform mat4 u_anchor_live = mat4(1.0);
uniform sampler2D u_anchor_tex : filter_nearest, repeat_disable;
uniform sampler2D u_size_curve : filter_linear, repeat_disable;
uniform sampler2D u_alpha_curve : filter_linear, repeat_disable;
uniform sampler2D u_ramp : filter_linear, repeat_disable;
uniform sampler2D u_color_pick : filter_linear, repeat_disable;
uniform sampler2D u_tex : filter_linear_mipmap, repeat_disable;
varying float v_age;
varying float v_rnd;
varying float v_age_s;
varying float v_pick;
varying float v_start;
varying float v_fade;
varying float v_shade;
varying float v_rib;
"""

const MOTION := """
float mvfx_ph(float id, float channel) {
	return mvfx_hash21(vec2(id * 0.1031 + channel * 7.77, channel * 3.33 + id * 0.0973));
}

vec3 mvfx_wander(float age, float rnd) {
	return vec3(sin(age * 3.1 + rnd * 40.0), sin(age * 2.3 + rnd * 71.0 + 1.7), sin(age * 2.7 + rnd * 13.0 + 4.1));
}

float mvfx_key(MvfxBurst b, float id) {
	return id + b.seed * 131.0 + b.instance_seed;
}

float mvfx_cycle_at(MvfxBurst b, float id, float t) {
	if (b.continuous < 0.5) {
		return 0.0;
	}
	float lmax = max(b.lifetime.y, 0.0001);
	float phase = (id + mvfx_ph(mvfx_key(b, id), 1.0)) / max(b.count, 1.0) * lmax;
	return floor((t - phase) / lmax);
}

vec4 mvfx_birth(MvfxBurst b, float id, float cycle) {
	float born = mvfx_ph(mvfx_key(b, id), 1.0);
	if (b.continuous < 0.5) {
		return vec4(0.0, born * b.window, born, 1.0);
	}
	float lmax = max(b.lifetime.y, 0.0001);
	float birth = (id + born) / max(b.count, 1.0) * lmax + cycle * lmax;
	float happened = ((b.prewarm < 0.5 && birth < 0.0) || birth > b.window) ? 0.0 : 1.0;
	return vec4(cycle, birth, clamp(birth / max(b.window, 0.0001), 0.0, 1.0), happened);
}

float mvfx_life_seed(MvfxBurst b, float id, float cycle) {
	return mvfx_key(b, id) + cycle * 17.0;
}

float mvfx_life(MvfxBurst b, float s) {
	return mix(b.lifetime.x, b.lifetime.y, mvfx_ph(s, 2.0));
}

void mvfx_launch(MvfxBurst b, float s, float born, out vec3 o, out vec3 v0) {
	float r1 = mvfx_ph(s, 4.0);
	float r2 = mvfx_ph(s, 5.0);
	float r3 = mvfx_ph(s, 6.0);
	float r4 = mvfx_ph(s, 7.0);
	float r5 = mvfx_ph(s, 8.0);

	vec3 axis = normalize(b.dir + vec3(0.0, 0.00001, 0.0));
	vec3 d;
	if (b.planar > 0.5) {
		float a = atan(axis.y, axis.x) + (r1 * 2.0 - 1.0) * b.spread * PI;
		d = vec3(cos(a), sin(a), 0.0);
	} else {
		float ct = mix(cos(b.spread * PI), 1.0, r1);
		float st = sqrt(max(1.0 - ct * ct, 0.0));
		float ph = r2 * TAU;
		vec3 up = abs(axis.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
		vec3 tx = normalize(cross(up, axis));
		vec3 ty = cross(axis, tx);
		d = axis * ct + (tx * cos(ph) + ty * sin(ph)) * st;
	}

	o = vec3(0.0);
	if (b.emit_shape > 3.5) {
		o = (vec3(r3, r4, r5) * 2.0 - 1.0) * b.box;
	} else if (b.emit_shape > 2.5) {
		o = (vec3(r3, r4, r5) * 2.0 - 1.0) * b.emit_size;
	} else if (b.emit_shape > 1.5) {
		float a = ((b.emit_sweep > 0.5 ? born : r3) - 0.5) * radians(b.emit_angle);
		o = b.planar > 0.5 ? vec3(cos(a), sin(a), 0.0) * b.emit_size.x : vec3(sin(a), 0.0, -cos(a)) * b.emit_size.x;
	} else if (b.emit_shape > 0.5) {
		if (b.planar > 0.5) {
			float a = r3 * TAU;
			o = vec3(cos(a), sin(a), 0.0) * sqrt(r4) * b.emit_size.x;
		} else {
			float z = r3 * 2.0 - 1.0;
			float a = r4 * TAU;
			float rr = sqrt(max(1.0 - z * z, 0.0));
			o = vec3(rr * cos(a), z, rr * sin(a)) * pow(r5, 0.3333) * b.emit_size.x;
		}
	}
	if (b.planar > 0.5) {
		o.z = 0.0;
	}
	if (b.radial > 0.0 && dot(o, o) > 0.0000001) {
		d = normalize(mix(d, normalize(o), b.radial));
	}
	o += b.origin + b.spot;
	v0 = d * mix(b.speed.x, b.speed.y, mvfx_ph(s, 9.0)) + b.launch;
}

vec3 mvfx_drag(float k, float age) {
	float x = k * age;
	float e = exp(-x);
	float f1 = x > 0.05 ? (1.0 - e) / k : age * (1.0 - x * 0.5 + x * x / 6.0);
	float f2 = x > 0.05 ? (age - f1) / k : age * age * (0.5 - x / 6.0 + x * x / 24.0);
	return vec3(e, f1, f2);
}

void mvfx_flight(MvfxBurst b, vec3 o, vec3 v0, float age, out vec3 pos, out vec3 vel) {
	vec3 f = mvfx_drag(b.drag, age);
	pos = o + v0 * f.y + b.gravity * f.z;
	vel = v0 * f.x + b.gravity * f.y;
}

float mvfx_land(MvfxBurst b, vec3 o, vec3 v0) {
	vec3 n = b.ground.xyz;
	if (dot(n, n) < 0.5) {
		return 1e9;
	}
	float h0 = dot(n, o) - b.ground.w;
	float vn = dot(n, v0);
	float gn = dot(n, b.gravity);
	if (h0 <= 0.0) {
		if (h0 < -0.0001 || vn <= 0.0) {
			return 0.0;
		}
		h0 = 0.0;
	}
	float k = b.drag;
	if (k < 0.0001) {
		float disc = vn * vn - 2.0 * gn * h0;
		if (vn < 0.0) {
			return disc < 0.0 ? 1e9 : 2.0 * h0 / (sqrt(disc) - vn);
		}
		return gn < 0.0 ? (vn + sqrt(max(disc, 0.0))) / (-gn) : 1e9;
	}
	float a = 0.0;
	if (gn - k * vn < 0.0) {
		if (gn >= 0.0) {
			return 1e9;
		}
		a = 1.0 / k + (h0 * k + max(vn, 0.0)) / (-gn);
		float aq = 2.0 * (vn + sqrt(max(vn * vn - 2.0 * gn * h0, 0.0))) / (-gn);
		vec3 fq = mvfx_drag(k, aq);
		if (h0 + vn * fq.y + gn * fq.z < 0.0) {
			a = min(a, aq);
		}
	} else if (vn >= 0.0) {
		return 1e9;
	}
	for (int i = 0; i < 10; i++) {
		vec3 f = mvfx_drag(k, a);
		float h = h0 + vn * f.y + gn * f.z;
		float dh = vn * f.x + gn * f.y;
		if (dh >= 0.0) {
			return 1e9;
		}
		a = max(a - h / dh, 0.0);
	}
	vec3 f = mvfx_drag(k, a);
	float miss = h0 + vn * f.y + gn * f.z;
	return abs(miss) < 0.001 * (1.0 + h0 + abs(vn) * a) ? a : 1e9;
}

void mvfx_bounce(MvfxBurst b, vec3 o, vec3 v0, float land, float age, out vec3 pos, out vec3 vel) {
	vec3 n = b.ground.xyz;
	vec3 pl;
	vec3 vl;
	mvfx_flight(b, o, v0, land, pl, vl);
	pl -= n * (dot(n, pl) - b.ground.w);
	float un = max(-dot(n, vl), 0.0);
	vec3 vt = vl - n * dot(n, vl);
	float g = max(-dot(n, b.gravity), 0.0001);
	float e = b.bounce;
	float f = max(1.0 - b.friction, 0.0001);
	float d1 = 2.0 * e * un / g;
	float tau = age - land;
	if (e < 0.001 || tau >= d1 / (1.0 - e)) {
		pos = pl + vt * (e < 0.001 ? 0.0 : f * d1 / (1.0 - f * e));
		vel = vec3(0.0);
		return;
	}
	float q = 1.0 - tau * (1.0 - e) / d1;
	float kb = floor(log(q) / log(e)) + 1.0;
	float s = tau - d1 * (1.0 - pow(e, kb - 1.0)) / (1.0 - e);
	float u = un * pow(e, kb);
	float fe = f * e;
	float slid = f * d1 * (1.0 - pow(fe, kb - 1.0)) / (1.0 - fe);
	float ft = pow(f, kb);
	pos = pl + vt * (slid + ft * s) + n * (u * s - 0.5 * g * s * s);
	vel = vt * ft + n * (u - g * s);
}

void mvfx_extras(MvfxBurst b, float s, float age, float life, float moving, inout vec3 pos, inout vec3 vel) {
	if (b.turbulence > 0.0) {
		float rnd = mvfx_ph(s, 3.0);
		vec3 w = mvfx_wander(age, rnd) - mvfx_wander(0.0, rnd);
		if (b.planar > 0.5) {
			w.z = 0.0;
		}
		pos += w * b.turbulence;
	}
	if (b.sway > 0.0) {
		float w = TAU * mix(b.sway_rate.x, b.sway_rate.y, mvfx_ph(s, 14.0));
		float ph = TAU * mvfx_ph(s, 13.0);
		float da = TAU * mvfx_ph(s, 15.0);
		vec3 side = b.planar > 0.5 ? vec3(1.0, 0.0, 0.0) : vec3(cos(da), 0.0, sin(da));
		pos += side * b.sway * (sin(w * age + ph) - sin(ph));
		vel += side * b.sway * w * cos(w * age + ph) * moving;
	}
	if (b.orbit.x != 0.0 || b.orbit.y != 0.0) {
		vec3 k = b.planar > 0.5 ? vec3(0.0, 0.0, 1.0) : normalize(b.orbit_axis);
		float w = radians(mix(b.orbit.x, b.orbit.y, mvfx_ph(s, 12.0)));
		float c = cos(w * age);
		float sn = sin(w * age);
		vec3 r = pos - b.origin;
		vec3 rr = r * c + cross(k, r) * sn + k * dot(k, r) * (1.0 - c);
		vel = vel * c + cross(k, vel) * sn + k * dot(k, vel) * (1.0 - c) + w * cross(k, rr) * moving;
		pos = b.origin + rr;
	}
	if (b.attract > 0.0) {
		float u = clamp(age / max(life, 0.0001), 0.0, 1.0);
		float w = b.attract * pow(u, b.attract_power);
		float dw = b.attract * b.attract_power * pow(max(u, 0.000001), b.attract_power - 1.0) / max(life, 0.0001);
		vec3 to = b.origin + b.attract_to - pos;
		vel = vel * (1.0 - w) + to * dw * moving;
		pos += to * w;
	}
}

void mvfx_motion(MvfxBurst b, float s, float born, float age, out vec3 pos, out vec3 vel, out float land) {
	vec3 o;
	vec3 v0;
	mvfx_launch(b, s, born, o, v0);
	land = mvfx_land(b, o, v0);
	if (age < land) {
		mvfx_flight(b, o, v0, age, pos, vel);
	} else if (b.on_ground > 1.5) {
		mvfx_bounce(b, o, v0, land, age, pos, vel);
	} else {
		mvfx_flight(b, o, v0, land, pos, vel);
		if (b.on_ground > 0.5) {
			vel = vec3(0.0);
		}
	}
	mvfx_extras(b, s, min(age, land), mvfx_life(b, s), age < land ? 1.0 : 0.0, pos, vel);
	if (dot(b.ground.xyz, b.ground.xyz) > 0.5) {
		float h = dot(b.ground.xyz, pos) - b.ground.w;
		pos -= b.ground.xyz * min(h, 0.0);
	}
}

vec4 mvfx_wrap(MvfxBurst b, vec3 p) {
	if (b.volume < 0.5) {
		return vec4(p, 1.0);
	}
	vec3 c = mix(b.origin, b.cam + b.cam_fwd * b.ahead, b.follow);
	vec3 h = max(b.box, vec3(0.0001));
	vec3 d = p - c;
	vec3 q = mix(d, mod(d + h, 2.0 * h) - h, b.wrap);
	vec3 edge = mix(vec3(1.0), (h - abs(q)) / h, b.wrap);
	float e = min(edge.x, min(edge.y, edge.z));
	return vec4(c + q, b.fade > 0.0 ? smoothstep(0.0, b.fade, e) : 1.0);
}

vec3 mvfx_anchor_point(float k, float r) {
	float col = min(mod(k, u_anchor_grid.x), u_anchor_grid.x - 1.0);
	vec4 a = texelFetch(u_anchor_tex, ivec2(int(col), int(r)), 0);
	return ((a.w > 0.5 ? u_anchor_live : u_anchor_baked) * vec4(a.xyz, 1.0)).xyz;
}

void mvfx_anchor(inout MvfxBurst b, float s, float tb) {
	if (u_anchor < 0.5) {
		return;
	}
	float x = (tb + u_anchor_grid.z) * u_anchor_grid.y;
	float k = floor(x);
	float f = x - k;
	float r0 = 0.0;
	float r1 = 0.0;
	float along = 0.0;
	if (u_anchor > 2.5) {
		r0 = min(floor(mvfx_ph(s, 21.0) * u_anchor_grid.w), u_anchor_grid.w - 1.0);
		r1 = r0;
	} else if (u_anchor > 1.5) {
		r1 = 1.0;
		along = mix(u_emit_along.x, u_emit_along.y, mvfx_ph(s, 21.0));
	}
	vec3 p0 = mix(mvfx_anchor_point(k, r0), mvfx_anchor_point(k, r1), along);
	vec3 p1 = mix(mvfx_anchor_point(k + 1.0, r0), mvfx_anchor_point(k + 1.0, r1), along);
	b.spot = mix(p0, p1, f);
	b.launch += (p1 - p0) * u_anchor_grid.y * u_inherit;
}

void mvfx_particle(inout MvfxBurst b, float id, float t, out vec3 pos, out vec3 vel, out vec4 info, out float s, out float born, out float land) {
	vec4 birth = mvfx_birth(b, id, mvfx_cycle_at(b, id, t));
	float age = t - birth.y;
	s = mvfx_life_seed(b, id, birth.x);
	born = birth.z;
	mvfx_anchor(b, s, birth.y);
	float life = mvfx_life(b, s);
	mvfx_motion(b, s, born, max(age, 0.0), pos, vel, land);
	float alive = birth.w;
	if (age < 0.0 || age >= life || (b.on_ground < 0.5 && age >= land)) {
		alive = 0.0;
	}
	info = vec4(clamp(age / max(life, 0.0001), 0.0, 1.0), mvfx_ph(s, 3.0), alive, age);
}

vec4 mvfx_event(MvfxBurst pb, float pid, float cycle, float spawn_on) {
	vec4 birth = mvfx_birth(pb, pid, cycle);
	float s = mvfx_life_seed(pb, pid, birth.x);
	float life = mvfx_life(pb, s);
	vec3 o;
	vec3 v0;
	mvfx_launch(pb, s, birth.z, o, v0);
	float land = mvfx_land(pb, o, v0);
	float when = spawn_on < 0.5 ? land : (pb.on_ground < 0.5 ? min(land, life) : life);
	float ok = birth.w > 0.5 && (spawn_on > 0.5 || land < life) ? 1.0 : 0.0;
	return vec4(birth.y + when, when, ok, birth.z);
}

void mvfx_child(inout MvfxBurst b, MvfxBurst pb, float id, float t, out vec3 pos, out vec3 vel, out vec4 info, out float s, out float fade, out float land) {
	float slot = floor(id / max(u_per, 1.0));
	float pid = floor(slot / max(u_gens, 1.0));
	float gen = slot - pid * u_gens;
	float cycle = mvfx_cycle_at(pb, pid, t);
	cycle -= mod(cycle - gen, max(u_gens, 1.0));
	vec4 ev = mvfx_event(pb, pid, cycle, u_spawn_on);
	vec3 at;
	vec3 at_vel;
	mvfx_motion(pb, mvfx_life_seed(pb, pid, pb.continuous > 0.5 ? cycle : 0.0), ev.w, ev.y, at, at_vel, land);
	vec4 wrapped = mvfx_wrap(pb, at);
	fade = wrapped.w;
	b.origin += wrapped.xyz;
	b.launch = u_inherit * at_vel;
	float age = t - ev.x;
	s = mvfx_life_seed(b, id, cycle);
	float life = mvfx_life(b, s);
	mvfx_motion(b, s, 0.0, max(age, 0.0), pos, vel, land);
	float alive = ev.z;
	if (age < 0.0 || age >= life || (b.on_ground < 0.5 && age >= land)) {
		alive = 0.0;
	}
	info = vec4(clamp(age / max(life, 0.0001), 0.0, 1.0), mvfx_ph(s, 3.0), alive, age);
}

vec3 mvfx_turn(vec3 v, vec3 k, float angle) {
	float c = cos(angle);
	float sn = sin(angle);
	return v * c + cross(k, v) * sn + k * dot(k, v) * (1.0 - c);
}

vec3 mvfx_rock(MvfxBurst b, float s, float age) {
	if (b.sway <= 0.0) {
		return vec3(1.0, 0.0, 0.0);
	}
	float w = TAU * mix(b.sway_rate.x, b.sway_rate.y, mvfx_ph(s, 14.0));
	float ph = TAU * mvfx_ph(s, 13.0);
	float da = TAU * mvfx_ph(s, 15.0);
	return vec3(-sin(da), 0.65 * cos(w * age + ph), cos(da));
}

mat3 mvfx_flat_axes(MvfxBurst b, float ang) {
	vec3 n = dot(b.ground.xyz, b.ground.xyz) > 0.5 ? b.ground.xyz : vec3(0.0, 1.0, 0.0);
	vec3 t1 = normalize(cross(abs(n.x) < 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 0.0, 1.0), n));
	vec3 t2 = cross(n, t1);
	t1 = mvfx_turn(t1, n, ang);
	t2 = mvfx_turn(t2, n, ang);
	return u_mesh > 0.5 ? mat3(t2, n, t1) : mat3(t1, t2, n);
}

float mvfx_settle(MvfxBurst b, float s, float born, float age, float land) {
	if (u_orient < 2.5 || b.on_ground < 0.5 || age < land || dot(b.ground.xyz, b.ground.xyz) < 0.5) {
		return 0.0;
	}
	vec3 o;
	vec3 v0;
	vec3 pl;
	vec3 vl;
	mvfx_launch(b, s, born, o, v0);
	mvfx_flight(b, o, v0, land, pl, vl);
	float un = max(-dot(b.ground.xyz, vl), 0.0);
	float g = max(-dot(b.ground.xyz, b.gravity), 0.0001);
	float span = (b.on_ground > 1.5 && b.bounce >= 0.001) ? 2.0 * b.bounce * un / (g * (1.0 - b.bounce)) : 0.0;
	return smoothstep(0.0, 1.0, (age - land) / max(span, 0.12));
}

mat3 mvfx_axes(MvfxBurst b, float s, float age, float spin, float rnd, float settle) {
	if (u_orient < 2.5) {
		return mvfx_flat_axes(b, rnd * TAU + spin * age);
	}
	mat3 lying = mvfx_flat_axes(b, rnd * TAU);
	if (settle >= 1.0) {
		return lying;
	}
	float ang = rnd * TAU + spin * age;
	float z = mvfx_ph(s, 16.0) * 2.0 - 1.0;
	float a = mvfx_ph(s, 17.0) * TAU;
	float rr = sqrt(max(1.0 - z * z, 0.0));
	vec3 k = vec3(rr * cos(a), z, rr * sin(a));
	vec3 rock = mvfx_rock(b, s, age);
	vec3 rk = vec3(rock.x, 0.0, rock.z);
	vec3 x = mvfx_turn(mvfx_turn(vec3(1.0, 0.0, 0.0), k, ang), rk, rock.y);
	vec3 y = mvfx_turn(mvfx_turn(vec3(0.0, 1.0, 0.0), k, ang), rk, rock.y);
	if (settle > 0.0) {
		x = normalize(mix(x, lying[0], settle) + vec3(0.0, 0.00001, 0.0));
		y = mix(y, lying[1], settle);
		y = normalize(y - x * dot(x, y) + vec3(0.00001, 0.0, 0.0));
	}
	return mat3(x, y, cross(x, y));
}

vec2 mvfx_corner(vec2 corner, vec2 screen_vel, float size, float aspect, float id, vec4 info, float key) {
	if (u_stretch > 0.0 || u_orient > 0.5) {
		float sp = length(screen_vel);
		vec2 dir = sp > 0.0001 ? screen_vel / sp : vec2(0.0, 1.0);
		vec2 perp = vec2(-dir.y, dir.x);
		return dir * corner.x * (size * aspect + u_stretch * sp) + perp * corner.y * size;
	}
	float ang = u_random_rot * info.y * TAU + radians(mix(u_spin.x, u_spin.y, mvfx_ph(key, 11.0))) * info.w;
	float c = cos(ang);
	float s = sin(ang);
	vec2 k = vec2(corner.x * aspect, corner.y);
	return vec2(k.x * c - k.y * s, k.x * s + k.y * c) * size;
}

float mvfx_particle_shape(vec2 uv, float age01, float rnd) {
	vec2 p = uv * 2.0 - 1.0;
	float d = length(p);
	float soft = max(u_edge_soft, 0.02);
	if (u_shape < 0.5) {
		return 1.0 - smoothstep(1.0 - 0.8 * soft, 1.0, d);
	} else if (u_shape < 1.5) {
		float across = 1.0 - smoothstep(0.0, mix(0.45, 1.0, soft), abs(p.y));
		float along = 1.0 - smoothstep(mix(0.7, 0.1, soft), 1.0, abs(p.x));
		return across * across * along;
	} else if (u_shape < 2.5) {
		return 1.0 - smoothstep(1.0 - 0.2 * soft - 0.02, 1.0, abs(p.x) + abs(p.y));
	} else if (u_shape < 3.5) {
		return 1.0 - smoothstep(0.0, 0.03 + 0.12 * soft, abs(d - 0.75) - 0.08);
	} else if (u_shape < 4.5) {
		float n = mvfx_noise(uv + rnd * 31.0, vec2(3.0), vec2(0.0), 3.0, floor(rnd * 10.0));
		float body = 1.0 - smoothstep(0.15, 1.0, d);
		return body * smoothstep(age01 * 0.55, age01 * 0.55 + 0.35 * soft + 0.03, n);
	}
	return 1.0;
}

vec2 mvfx_flipbook(vec2 uv) {
	float frames = u_frames > 0.5 ? min(u_frames, u_tiles.x * u_tiles.y) : u_tiles.x * u_tiles.y;
	float f = u_fps > 0.0 ? floor(v_age_s * u_fps) : min(floor(v_age * frames), frames - 1.0);
	f = mod(f + (u_random_frame > 0.5 ? floor(v_start * frames) : 0.0), frames);
	return (uv + vec2(mod(f, u_tiles.x), floor(f / u_tiles.x))) / u_tiles;
}

vec4 mvfx_particle_color(vec2 uv, vec2 frag) {
	float a = 1.0;
	if (u_ribbon > 0.0) {
		float across = 1.0 - abs(uv.y * 2.0 - 1.0);
		a = smoothstep(0.0, 0.25 + 0.75 * max(u_edge_soft, 0.02), across) * (1.0 - v_rib);
	} else if (u_mesh < 0.5) {
		a = mvfx_particle_shape(uv, v_age, v_rnd);
	}
	vec4 ramp = texture(u_ramp, vec2(clamp(v_age, 0.008, 0.992), 0.5));
	vec3 rgb = ramp.rgb;
	if (u_shape > 4.5) {
		vec4 tex = texture(u_tex, u_tiles.x * u_tiles.y > 1.5 ? mvfx_flipbook(uv) : uv);
		rgb *= tex.rgb;
		a *= tex.a;
	}
	if (u_color_random > 0.5) {
		vec4 pick = texture(u_color_pick, vec2(clamp(v_pick, 0.008, 0.992), 0.5));
		rgb *= pick.rgb;
		a *= pick.a;
	}
	rgb *= 1.0 - u_shade * (1.0 - v_shade);
	a *= ramp.a * texture(u_alpha_curve, vec2(clamp(v_age, 0.008, 0.992), 0.5)).r * u_opacity * v_fade;
	a *= 1.0 - u_flicker * (0.5 + 0.5 * sin(v_age * 37.0 + v_rnd * 50.0));
	a = mvfx_alpha_steps(clamp(a, 0.0, 1.0), u_alpha_steps);
	a = mvfx_scanlines(a, frag.y, u_scanlines);
	return vec4(rgb * u_emission, a);
}
"""

const ANCHOR_ONLY := {
	"\tmvfx_anchor(b, s, birth.y);\n": "",
	"void mvfx_particle(inout MvfxBurst b,": "void mvfx_particle(MvfxBurst b,",
	"\to += b.origin + b.spot;\n": "\to += b.origin;\n",
}

const PLACE_SELF := """	MvfxBurst b = mvfx_self(%s);
	vec3 pos;
	vec3 vel;
	vec4 info;
	float s;
	float born;
	float land;
	mvfx_particle(b, id, u_t, pos, vel, info, s, born, land);
	vec4 wrapped = mvfx_wrap(b, pos);
	vec3 shift = wrapped.xyz - pos;
	float fade = wrapped.w;
	pos = wrapped.xyz;
"""

const PASS_WRAP := """	float gens = max(u_pass.y, 1.0);
	float gen = mod(id, gens);
	id = floor(id / gens);
	float kn = floor(u_t / max(u_pass.x, 0.0001));
	float k = kn - mod(kn - gen, gens);
	b.instance_seed += k * 7.31;
	mvfx_particle(b, id, u_t - k * u_pass.x, pos, vel, info, s, born, land);
	if (k < 0.0 || k >= u_pass.z) {
		info.z = 0.0;
	}
"""

const BEHIND := """	vec3 behind = u_behind_inv * (texture(u_behind, vec2(clamp(b.continuous > 0.5 ? born : 0.0, 0.0, 1.0), 0.5)).xyz - u_behind_now);
	pos += behind;
"""

const BEHIND_UNIFORMS := "uniform sampler2D u_behind : filter_linear, repeat_disable;\nuniform vec3 u_behind_now = vec3(0.0);\nuniform mat3 u_behind_inv = mat3(1.0);\n"

const PLACE_CHILD := """	MvfxBurst b = mvfx_self(%s);
	MvfxBurst pb = mvfx_parent(%s);
	vec3 pos;
	vec3 vel;
	vec4 info;
	float s;
	float fade;
	float born = 0.0;
	float land;
	mvfx_child(b, pb, id, u_t, pos, vel, info, s, fade, land);
	vec3 shift = vec3(0.0);
"""

const PICKS := """	v_age = info.x;
	v_rnd = info.y;
	v_age_s = info.w;
	v_pick = mvfx_ph(s, 18.0);
	v_start = mvfx_ph(s, 20.0);
	v_fade = fade;
	v_shade = 1.0;
	v_rib = 0.0;
	float key = mvfx_key(b, id);
	float size_pick = mix(u_size.x, u_size.y, mvfx_ph(key, 10.0));
	float size = size_pick * texture(u_size_curve, vec2(clamp(info.x, 0.008, 0.992), 0.5)).r * info.z;
	float aspect = mix(u_aspect.x, u_aspect.y, mvfx_ph(s, 19.0));
	float spin = radians(mix(u_spin.x, u_spin.y, mvfx_ph(key, 11.0)));
	float settled = (info.w >= land && dot(vel, vel) == 0.0) ? 1.0 : 0.0;
	float settle = mvfx_settle(b, s, born, info.w, land);
	bool grounded = dot(b.ground.xyz, b.ground.xyz) > 0.5 && info.w >= land;
	vec3 up = dot(b.ground.xyz, b.ground.xyz) > 0.5 ? b.ground.xyz : vec3(0.0, 1.0, 0.0);
"""

const RIBBON_POINT := """	float life_k = max(mvfx_life(b, s), 0.0001);
	float age_k = max(info.w - VERTEX.x * u_ribbon, 0.0);
	vec3 pk;
	vec3 vk;
	float lk;
	mvfx_motion(b, s, born, age_k, pk, vk, lk);
	pk += shift;
	v_age = clamp(age_k / life_k, 0.0, 1.0);
	v_rib = VERTEX.x;
	float width = size_pick * texture(u_size_curve, vec2(clamp(v_age, 0.008, 0.992), 0.5)).r * info.z;
"""

const VERTEX_3D := """
void vertex() {
	float id = float(INSTANCE_ID);
	mat4 inv_model = inverse(MODEL_MATRIX);
	vec3 cam = (inv_model * vec4(INV_VIEW_MATRIX[3].xyz, 1.0)).xyz;
	vec3 fwd = normalize((inv_model * vec4(-INV_VIEW_MATRIX[2].xyz, 0.0)).xyz);
%s%s	float unit = length(MODEL_MATRIX[0].xyz);
	if (u_ribbon > 0.0) {
%s		vec4 vs = VIEW_MATRIX * MODEL_MATRIX * vec4(pk, 1.0);
		vec2 tv = (VIEW_MATRIX * MODEL_MATRIX * vec4(vk, 0.0)).xy;
		float tl = length(tv);
		vec2 side = tl > 0.00001 ? vec2(-tv.y, tv.x) / tl : vec2(0.0, 1.0);
		POSITION = PROJECTION_MATRIX * vec4(vs.xy + side * VERTEX.y * width * unit, vs.z, 1.0);
	} else if (u_mesh > 0.5 || u_orient > 1.5) {
		mat3 ax = mvfx_axes(b, s, info.w, spin, info.y, settle);
		vec3 local = u_mesh > 0.5 ? VERTEX * vec3(aspect, 1.0, 1.0) : vec3(VERTEX.x * aspect, VERTEX.y, 0.0);
		if (u_mesh > 0.5 && u_orient < 1.5) {
			ax = mat3(1.0);
			if (u_orient > 0.5) {
				vec3 yv = length(vel) > 0.00001 ? normalize(vel) : vec3(0.0, 1.0, 0.0);
				vec3 xv = normalize(cross(yv, abs(yv.z) < 0.9 ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0)));
				ax = mat3(xv, yv, cross(xv, yv));
			}
		}
		vec3 nrm = u_mesh > 0.5 ? ax * NORMAL : ax[2];
		v_shade = abs(normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(nrm, 0.0)).xyz).z);
		vec3 ext = u_extent * vec3(aspect, 1.0, 1.0) * size;
		float reach = abs(dot(ax[0], up)) * ext.x + abs(dot(ax[1], up)) * ext.y + abs(dot(ax[2], up)) * ext.z;
		float h = dot(up, pos) - b.ground.w;
		vec3 lift = up * ((grounded ? max(reach - h, 0.0) : 0.0) + ((settled > 0.5 || (u_orient > 1.5 && u_orient < 2.5)) ? size * 0.03 : 0.0));
		POSITION = PROJECTION_MATRIX * VIEW_MATRIX * MODEL_MATRIX * vec4(pos + lift + ax * local * size, 1.0);
	} else {
		pos += grounded ? up * size * 0.5 : vec3(0.0);
		vec4 vs = VIEW_MATRIX * MODEL_MATRIX * vec4(pos, 1.0);
		vec3 vv = (VIEW_MATRIX * MODEL_MATRIX * vec4(vel, 0.0)).xyz;
		vec2 off = mvfx_corner(VERTEX.xy, vv.xy, size * unit, aspect, id, info, key);
		POSITION = PROJECTION_MATRIX * vec4(vs.xyz + vec3(off, 0.0), 1.0);
	}
}

void fragment() {
	vec4 c = mvfx_particle_color(UV, FRAGCOORD.xy);
	ALBEDO = c.rgb;
	ALPHA = c.a;
}
"""

const VERTEX_2D := """
void vertex() {
	float id = float(INSTANCE_ID);
	mat4 from_clip = inverse(SCREEN_MATRIX * CANVAS_MATRIX * MODEL_MATRIX);
	vec3 cam = vec3((from_clip * vec4(0.0, 0.0, 0.0, 1.0)).xy, 0.0);
	vec2 view_half = abs((from_clip * vec4(1.0, 0.0, 0.0, 0.0)).xy) + abs((from_clip * vec4(0.0, 1.0, 0.0, 0.0)).xy);
%s%s	if (u_ribbon > 0.0) {
%s		float tl = length(vk.xy);
		vec2 side = tl > 0.00001 ? vec2(-vk.y, vk.x) / tl : vec2(0.0, 1.0);
		VERTEX = pk.xy + side * VERTEX.y * width;
	} else if (u_orient > 2.5) {
		float flip = mix(cos(info.y * TAU + spin * info.w), 1.0, settle);
		vec3 rock = mvfx_rock(b, s, info.w);
		float ang = u_random_rot * info.y * TAU + (b.sway > 0.0 ? rock.y * (1.0 - settle) : 0.0);
		vec2 k = vec2(VERTEX.x * aspect * (abs(flip) < 0.06 ? sign(flip + 0.0001) * 0.06 : flip), VERTEX.y);
		v_shade = abs(flip);
		VERTEX = pos.xy + vec2(k.x * cos(ang) - k.y * sin(ang), k.x * sin(ang) + k.y * cos(ang)) * size;
	} else {
		VERTEX = pos.xy + mvfx_corner(VERTEX, vel.xy, size, aspect, id, info, key);
	}
}

void fragment() {
	vec4 c = mvfx_particle_color(UV, FRAGCOORD.xy);
	vec3 rgb = mix(c.rgb, pow(max(c.rgb, vec3(0.0)), vec3(1.0 / 2.2)), u_to_srgb);
	COLOR = vec4(rgb, c.a);
}
"""

var material: ShaderMaterial
var multimesh: MultiMesh
var count := 1
var continuous := false
var max_life := 1.0
var origin := Vector3.ZERO
var motion: Dictionary = {}
var frame_ground := Vector4.ZERO
var frame_gravity := Vector3.ZERO
var parent_layer = null
var extent := Vector3(0.5, 0.5, 0.0)
var orphan := false
var anchor_path = null
var _gravity := Vector3.ZERO
var _children_life := 0.0
var frame_emit_size = null
var sustain_mode := ""
var pass_gens := 1

static var _shaders: Dictionary = {}
static var _identity_buffers: Dictionary = {}


static func shader_code(space: String, blend: String, options: Dictionary = {}) -> String:
	var backing := float(options.get("backing", 0.0)) if blend == "add" else 0.0
	var blend_mode := "blend_mix" if blend == "mix" else ("blend_premul_alpha" if backing > 0.0 else "blend_add")
	var head := ""
	if space == "3d":
		head = "shader_type spatial;\nrender_mode unshaded, cull_disabled, %s, shadows_disabled, fog_disabled, %s;\n" % [
			"depth_draw_always" if options.get("depth", false) else "depth_draw_never", blend_mode,
		]
	else:
		head = "shader_type canvas_item;\nrender_mode unshaded, %s;\n" % blend_mode
	var child: bool = options.get("child", false)
	var params := _uniform_block("u_") + (_uniform_block("p_") if child else "")
	var structs := "struct MvfxBurst {\n" + _struct_fields() + STRUCT_EXTRA + "};\n" + _builder("mvfx_self", "u_") + (_builder("mvfx_parent", "p_") if child else "")
	var cam_args := "cam, fwd, vec2(0.0)" if space == "3d" else "cam, vec3(0.0), view_half"
	var parent_args := "(u_child_xform * vec4(cam, 1.0)).xyz, normalize(mat3(u_child_xform) * fwd), vec2(0.0)"
	if space != "3d":
		parent_args = "(u_child_xform * vec4(cam, 1.0)).xyz, vec3(0.0), " + \
				"abs((mat3(u_child_xform) * vec3(view_half.x, 0.0, 0.0)).xy) + abs((mat3(u_child_xform) * vec3(0.0, view_half.y, 0.0)).xy)"
	var place := (PLACE_CHILD % [cam_args, parent_args]) if child else (PLACE_SELF % cam_args)
	var behind_ribbon := false
	if options.get("behind", false) and not child:
		place = place.replace("\tvec4 wrapped = mvfx_wrap(b, pos);\n", BEHIND + "\tvec4 wrapped = mvfx_wrap(b, pos);\n")
		head += BEHIND_UNIFORMS
		behind_ribbon = true
	if options.get("passes", false) and not child:
		place = place.replace("\tmvfx_particle(b, id, u_t, pos, vel, info, s, born, land);\n", PASS_WRAP)
		head += "uniform vec4 u_pass = vec4(1.0, 1.0, 1.0, 0.0);\n"
	var vertex := (VERTEX_3D if space == "3d" else VERTEX_2D) % [place, PICKS, RIBBON_POINT.indent("\t")]
	if behind_ribbon:
		vertex = vertex.replace("pk += shift;", "pk += shift + behind;")
	var motion_code := MOTION
	if not child:
		motion_code = motion_code.substr(0, motion_code.find("vec4 mvfx_event(")) + motion_code.substr(motion_code.find("vec3 mvfx_turn("))
	if not options.get("anchor", false):
		for k in ANCHOR_ONLY:
			motion_code = motion_code.replace(k, ANCHOR_ONLY[k])
	var over := {"backing": backing, "keep_hue": options.get("keep_hue", false)}
	if space == "3d":
		vertex = vertex.replace("\tALBEDO = c.rgb;\n\tALPHA = c.a;\n", "\tALBEDO = c.rgb;\n\tALPHA = c.a;\n" + Compiler.over_bright("ALBEDO", "ALPHA", over))
	else:
		if over.keep_hue:
			vertex = vertex.replace("\tvec3 rgb = mix(c.rgb,", Compiler.KEEP_HUE % ["c.rgb", "c.rgb", "c.rgb", "c.rgb"] + "\tvec3 rgb = mix(c.rgb,")
		if backing > 0.0:
			vertex = vertex.replace("\tCOLOR = vec4(rgb, c.a);\n", "\tCOLOR = vec4(rgb * c.a, c.a * %s);\n" % Compiler._lit(backing))
	return head + params + UNIFORMS + structs + "\n" + Compiler.library() + motion_code + vertex


static func shader_for(space: String, blend: String, options: Dictionary = {}) -> Shader:
	var key := "%s %s %s %s %s" % [space, blend, options.get("child", false), options.get("depth", false), options.get("anchor", false)]
	if options.get("passes", false):
		key += " passes"
	if options.get("behind", false):
		key += " behind"
	if float(options.get("backing", 0.0)) > 0.0 or options.get("keep_hue", false):
		key += " over %s %s" % [str(options.get("backing", 0.0)), str(options.get("keep_hue", false))]
	if not _shaders.has(key):
		_shaders[key] = Binding.shader_for(shader_code(space, blend, options))
	return _shaders[key]


static func _identities(n: int, three_d: bool) -> PackedFloat32Array:
	var key := n * 2 + (1 if three_d else 0)
	if not _identity_buffers.has(key):
		var out := PackedFloat32Array([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0] if three_d else [1, 0, 0, 0, 0, 1, 0, 0])
		var size := out.size() * n
		while out.size() < size:
			out.append_array(out.slice(0, mini(out.size(), size - out.size())))
		_identity_buffers[key] = out
	return _identity_buffers[key]


static func _uniform_block(prefix: String) -> String:
	var out := ""
	for p in PARAMS:
		out += "uniform %s %s%s = %s;\n" % [p[1], prefix, _uniform_name(p), p[2]]
	return out


static func _uniform_name(p: Array) -> String:
	return p[3] if p.size() > 3 else p[0]


static func _struct_fields() -> String:
	var out := ""
	for p in PARAMS:
		out += "\t%s %s;\n" % [p[1], p[0]]
	return out


static func _builder(fn: String, prefix: String) -> String:
	var out := "MvfxBurst %s(vec3 cam, vec3 fwd, vec2 view_half) {\n\tMvfxBurst b;\n" % fn
	for p in PARAMS:
		out += "\tb.%s = %s%s;\n" % [p[0], prefix, _uniform_name(p)]
	out += "\tvec3 auto_box = view_half.x > 0.0 ? vec3(view_half * 1.04 + vec2(%smargin), 0.0) : vec3(0.0);\n" % prefix
	out += "\tb.box = vec3(%semit_size.x > 0.0 ? %semit_size.x : auto_box.x, %semit_size.y > 0.0 ? %semit_size.y : auto_box.y, %semit_size.z);\n" % [prefix, prefix, prefix, prefix, prefix]
	out += "\tb.launch = vec3(0.0);\n\tb.spot = vec3(0.0);\n\tb.cam = cam;\n\tb.cam_fwd = fwd;\n\treturn b;\n}\n"
	return out


func set_alive(alive: bool) -> void:
	super.set_alive(alive and not orphan)


func stretches_itself() -> bool:
	return true


func leaves_behind() -> bool:
	return def.get("leave_behind", false) and Values.is_curve(def.get("position")) and parent_layer == null and anchor_path == null and not def.has("follow") and not def.has("span") and not ctx.looping and not ctx.sustained


func _bake_behind() -> ImageTexture:
	var samples := 256
	var img := Image.create(samples, 1, false, Image.FORMAT_RGBF)
	var window := float(motion.get("window", 0.0))
	var life := float(def.get("life", 0.0))
	for i in samples:
		var t := window * float(i) / float(samples - 1)
		var u := Style.warp(clampf(t / life, 0.0, 1.0), ctx.style) if life > 0.0 else 0.0
		var p := _position_at(u)
		img.set_pixel(i, 0, Color(p.x, p.y, p.z))
	return ImageTexture.create_from_image(img)


func _position_at(u: float) -> Vector3:
	if is_3d:
		return Values.v3(def.get("position", 0), u)
	var p2 := Values.v2(def.get("position", 0), u)
	return Vector3(p2.x, p2.y, 0.0)


func tail() -> float:
	if parent_layer != null:
		return parent_layer.max_life + max_life
	return max_life + _children_life


func set_origin(at: Vector3) -> void:
	origin = at


func build(parent: Node) -> void:
	var lifetime: Array = def.get("lifetime", [0.3, 0.6])
	max_life = max(float(lifetime[1]), 0.0001)
	if def.has("parent"):
		parent_layer = _find_parent()
		orphan = parent_layer == null
	var rate := float(def.get("rate", 0.0))
	if parent_layer != null:
		continuous = parent_layer.continuous
		var gens := int(ceil(max_life / parent_layer.max_life)) + 1 if continuous else 1
		count = clampi(parent_layer.count * int(def.get("count", 24)) * gens, 1, MAX_CHILD_INSTANCES)
	elif orphan:
		count = 1
	else:
		continuous = rate > 0.0
		count = clampi(int(ceil(rate * max_life)), 1, 4000) if continuous else int(def.get("count", 24))
	for other in ctx.spec.get("layers", []):
		if other.get("parent", "") == def["id"] and other.get("enabled", true):
			_children_life = max(_children_life, float(other.get("lifetime", [0.0, 0.0])[1]))
	if sustain_mode == "passes":
		pass_gens = clampi(preload("sustain.gd").generations(def, ctx.sustain_plan), 1, maxi(int(float(MAX_CHILD_INSTANCES) / float(maxi(count, 1))), 1))
	if def.get("emit_shape") == "anchor" and parent_layer == null and ctx.anchors != null:
		anchor_path = AnchorPath.new()
		anchor_path.setup(ctx.anchors.tracks_of(str(def.get("emit_anchor", ""))), max_life + 2.0 / AnchorPath.RATE)

	var has_mesh := def.has("mesh") and float(def.get("ribbon", 0.0)) <= 0.0
	material = ShaderMaterial.new()
	var shader_options := {
		"child": parent_layer != null,
		"depth": has_mesh and def.get("blend", "add") == "mix",
		"anchor": anchor_path != null,
		"passes": sustain_mode == "passes",
		"behind": leaves_behind(),
		"backing": float(def.get("backing", 0.0)),
		"keep_hue": def.get("keep_hue", false),
	}
	var gpu_options := _burst_gpu_options()
	gpu = not gpu_options.is_empty()
	if gpu:
		material.shader = _made("gpu_shader", func(): return Binding.shader_for(_gpu_shader_code(shader_code(ctx.space, def.get("blend", "add"), shader_options), gpu_options)))
	else:
		material.shader = shader_for(ctx.space, def.get("blend", "add"), shader_options)

	multimesh = MultiMesh.new()
	if float(def.get("ribbon", 0.0)) > 0.0:
		multimesh.mesh = _made("mesh", func(): return ribbon_mesh(int(def.get("ribbon_segments", 8)), is_3d))
	elif has_mesh:
		multimesh.mesh = _made("mesh", func(): return Meshes.build(def["mesh"], ctx.space, ctx.spec.get("_assets", {})))
	else:
		multimesh.mesh = _made("mesh", func(): return Meshes.quad(Vector2.ONE, is_3d))
	if has_mesh and is_3d:
		var box: AABB = multimesh.mesh.get_aabb()
		extent = Vector3(maxf(absf(box.position.x), absf(box.end.x)), maxf(absf(box.position.y), absf(box.end.y)), maxf(absf(box.position.z), absf(box.end.z)))
	multimesh.transform_format = MultiMesh.TRANSFORM_3D if is_3d else MultiMesh.TRANSFORM_2D
	multimesh.instance_count = count * pass_gens
	multimesh.buffer = _identities(count * pass_gens, is_3d)
	multimesh.custom_aabb = AABB(Vector3(-10000, -10000, -10000), Vector3(20000, 20000, 20000))

	if is_3d:
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = multimesh
		mi.material_override = material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		material.render_priority = priority()
		node = mi
	else:
		var mi2 := MultiMeshInstance2D.new()
		mi2.multimesh = multimesh
		mi2.material = material
		node = mi2
	node.name = def["id"]
	if parent_layer != null and parent_layer.node != null:
		parent_layer.node.add_child(node)
	else:
		parent.add_child(node)
	_set_constants()


func _find_parent():
	for layer in ctx.layers:
		if layer.def.get("id", "") == def["parent"] and layer.get_script() == get_script():
			return layer
	return null


static func ribbon_mesh(segments: int, three_d: bool) -> ArrayMesh:
	var v3 := PackedVector3Array()
	var v2 := PackedVector2Array()
	var uvs := PackedVector2Array()
	for i in segments + 1:
		var x := float(i) / float(segments)
		for side in [-0.5, 0.5]:
			if three_d:
				v3.append(Vector3(x, side, 0.0))
			else:
				v2.append(Vector2(x, side))
			uvs.append(Vector2(x, side + 0.5))
	var normals = null
	if three_d:
		normals = PackedVector3Array()
		normals.resize(v3.size())
		normals.fill(Vector3.BACK)
	return Meshes._commit(v3 if three_d else v2, uvs, Meshes._strip_indices(segments + 1), normals)


func _motion_constants() -> Dictionary:
	var lifetime: Array = def.get("lifetime", [0.3, 0.6])
	var speed: Array = def.get("speed", [2, 5])
	var dir: Array = def.get("direction", [0, 1, 0])
	var emit_size: Array = def.get("emit_size", [0, 0, 0])
	var orbit: Array = def.get("orbit", [0, 0])
	var axis: Array = def.get("orbit_axis", [0, 1, 0])
	var to: Array = def.get("attract_to", [0, 0, 0])
	var sway_rate: Array = def.get("sway_rate", [0.5, 1.2])
	var window := float(def.get("life", 0.0))
	var source: Dictionary = parent_layer.def if parent_layer != null else def
	if continuous and ctx.spec.get("loop", false):
		window = 1.0e9
	elif not ctx.spec.get("loop", false):
		window = clampf(window, 0.0, max(float(ctx.spec.get("duration", 1.0)) - float(source.get("start", 0.0)), 0.0))
	var volume: bool = def.get("emit_shape", "point") == "volume"
	var has_ground := def.has("ground")
	return {
		"count": float(count),
		"seed": float(def.get("seed", 1)),
		"continuous": 1.0 if continuous else 0.0,
		"prewarm": 1.0 if def.get("prewarm", false) else 0.0,
		"window": window,
		"lifetime": Vector2(float(lifetime[0]), float(lifetime[1])),
		"speed": Vector2(float(speed[0]), float(speed[1])),
		"dir": _vec3(dir),
		"spread": float(def.get("spread", 1.0)),
		"radial": float(def.get("radial", 0.0)),
		"drag": float(def.get("drag", 0.0)),
		"emit_shape": 1.0 if def.get("emit_shape") == "anchor" else float(EMIT_SHAPES.find(def.get("emit_shape", "point"))),
		"emit_size": _vec3(emit_size),
		"emit_angle": float(def.get("emit_angle", 360.0)),
		"emit_sweep": 1.0 if def.get("emit_sweep", false) else 0.0,
		"turbulence": float(def.get("turbulence", 0.0)),
		"flat": 0.0 if is_3d else 1.0,
		"on_ground": float(ON_GROUND.find(def.get("on_ground", "die"))) if has_ground else 0.0,
		"bounce": float(def.get("bounce", 0.4)),
		"friction": float(def.get("friction", 0.3)),
		"orbit": Vector2(float(orbit[0]), float(orbit[1])),
		"orbit_axis": _vec3(axis).normalized() if _vec3(axis).length() > 0.0 else Vector3.UP,
		"attract": float(def.get("attract", 0.0)),
		"attract_to": _vec3(to),
		"attract_power": float(def.get("attract_power", 2.0)),
		"sway": float(def.get("sway", 0.0)),
		"sway_rate": Vector2(float(sway_rate[0]), float(sway_rate[1])),
		"volume": 1.0 if volume else 0.0,
		"wrap": Vector3(1.0, 0.0 if has_ground else 1.0, 1.0 if is_3d else 0.0) if volume else Vector3.ZERO,
		"follow": 1.0 if (volume and def.get("follow_camera", true)) else 0.0,
		"ahead": float(def.get("volume_ahead", 0.0)),
		"fade": float(def.get("volume_fade", 0.15)),
		"margin": 2.0 * float(def.get("size", [0.05, 0.12])[1]),
	}


static func _vec3(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]) if a.size() > 2 else 0.0)


func _set_constants() -> void:
	var m := material
	var size: Array = def.get("size", [0.05, 0.12])
	var spin: Array = def.get("spin", [0, 0])
	var aspect: Array = def.get("aspect", [1, 1])
	var tiles: Array = def.get("tiles", [1, 1])
	var g = def.get("gravity", 0)
	var gravity := Vector3.ZERO
	if g is Array:
		gravity = Vector3(float(g[0]), float(g[1]), float(g[2]) if g.size() > 2 else 0.0)
	else:
		gravity = Vector3(0.0, float(g), 0.0)
	_gravity = gravity
	motion = _motion_constants()
	for k in motion:
		m.set_shader_parameter("u_" + k, motion[k])
	m.set_shader_parameter("u_gravity", gravity)
	if parent_layer != null:
		for k in parent_layer.motion:
			m.set_shader_parameter("p_" + k, parent_layer.motion[k])
		var per := int(def.get("count", 24))
		m.set_shader_parameter("u_per", float(per))
		m.set_shader_parameter("u_gens", float(int(ceil(max_life / parent_layer.max_life)) + 1) if continuous else 1.0)
		m.set_shader_parameter("u_spawn_on", 1.0 if def.get("spawn_on", "land") == "death" else 0.0)
		m.set_shader_parameter("u_inherit", float(def.get("inherit_velocity", 0.0)))
	m.set_shader_parameter("u_size", Vector2(float(size[0]), float(size[1])))
	m.set_shader_parameter("u_stretch", float(def.get("stretch", 0.0)))
	m.set_shader_parameter("u_spin", Vector2(float(spin[0]), float(spin[1])))
	var shape: String = def.get("shape", "dot")
	m.set_shader_parameter("u_random_rot", 1.0 if (shape in ["diamond", "smoke", "texture"] or float(spin[0]) != 0.0 or float(spin[1]) != 0.0) else 0.0)
	m.set_shader_parameter("u_flicker", float(def.get("flicker", 0.0)))
	m.set_shader_parameter("u_shape", float(SHAPES.find(shape)))
	m.set_shader_parameter("u_orient", float(ORIENTS.find(def.get("orient", "camera"))))
	m.set_shader_parameter("u_aspect", Vector2(float(aspect[0]), float(aspect[1])))
	m.set_shader_parameter("u_mesh", 1.0 if (def.has("mesh") and float(def.get("ribbon", 0.0)) <= 0.0) else 0.0)
	m.set_shader_parameter("u_shade", float(def.get("shade", 0.0)))
	m.set_shader_parameter("u_extent", extent)
	m.set_shader_parameter("u_tiles", Vector2(maxf(float(tiles[0]), 1.0), maxf(float(tiles[1]), 1.0)))
	m.set_shader_parameter("u_frames", float(def.get("frames", 0)))
	m.set_shader_parameter("u_fps", float(def.get("fps", 0.0)))
	m.set_shader_parameter("u_random_frame", 1.0 if def.get("random_frame", false) else 0.0)
	m.set_shader_parameter("u_ribbon", float(def.get("ribbon", 0.0)))
	m.set_shader_parameter("u_edge_soft", clampf(1.0 - float(ctx.style.get("edge_hardness", 0.0)), 0.02, 1.0))
	m.set_shader_parameter("u_alpha_steps", float(ctx.style.get("alpha_steps", 0)))
	m.set_shader_parameter("u_scanlines", float(ctx.style.get("scanlines", 0.0)))
	m.set_shader_parameter("u_to_srgb", 1.0 if (not is_3d and not ctx.hdr_2d) else 0.0)
	var ramps: Dictionary = _made("ramps", _bake_ramps)
	for k in ramps:
		m.set_shader_parameter(k, ramps[k])
	if def.has("color_random"):
		m.set_shader_parameter("u_color_random", 1.0)
	if def.has("texture"):
		m.set_shader_parameter("u_tex", Binding.load_texture(ctx.spec.get("_assets", {}).get(def["texture"], {})))
	if leaves_behind():
		m.set_shader_parameter("u_behind", _made("behind", _bake_behind))
	if anchor_path != null:
		var along: Array = def.get("emit_along", [0, 1])
		var n: int = anchor_path.tracks.size()
		m.set_shader_parameter("u_anchor", 1.0 if n <= 1 else (2.0 if n == 2 else 3.0))
		m.set_shader_parameter("u_emit_along", Vector2(float(along[0]), float(along[1])))
		m.set_shader_parameter("u_inherit", float(def.get("inherit_velocity", 0.0)))
		m.set_shader_parameter("u_anchor_tex", anchor_path.texture)
		m.set_shader_parameter("u_anchor_grid", Vector4(anchor_path.columns, anchor_path.rate, float(def.get("start", 0.0)), anchor_path.rows))


func _bake_ramps() -> Dictionary:
	var out := {
		"u_size_curve": ImageTexture.create_from_image(Values.bake_curve01(def.get("size_over_life", [[0, 1], [1, 0]]))),
		"u_alpha_curve": ImageTexture.create_from_image(Values.bake_curve01(def.get("alpha_over_life", [[0, 1], [1, 0]]))),
		"u_ramp": ImageTexture.create_from_image(Values.bake_gradient(_stops(def.get("color", "$primary")), ctx.palette)),
	}
	if def.has("color_random"):
		out["u_color_pick"] = ImageTexture.create_from_image(Values.bake_gradient(_stops(def["color_random"]), ctx.palette))
	return out


static func _stops(color) -> Array:
	return color if (color is Array and not color.is_empty() and color[0] is Array) else [[0.0, color], [1.0, color]]


func _ground_plane() -> Vector4:
	if not def.has("ground"):
		return Vector4.ZERO
	var h := float(def["ground"])
	if is_3d:
		var rel: Transform3D = (ctx.host as Node3D).global_transform.affine_inverse() * (node as Node3D).global_transform
		var nl: Vector3 = rel.basis.transposed() * Vector3.UP
		var d := h - Vector3.UP.dot(rel.origin)
		var len3 := maxf(nl.length(), 0.000001)
		return Vector4(nl.x / len3, nl.y / len3, nl.z / len3, d / len3)
	var rel2: Transform2D = (ctx.host as Node2D).global_transform.affine_inverse() * (node as Node2D).global_transform
	var up := Vector2(0.0, -1.0)
	var nl2 := Vector2(rel2.x.dot(up), rel2.y.dot(up))
	var d2 := -h - up.dot(rel2.origin)
	var len2 := maxf(nl2.length(), 0.000001)
	return Vector4(nl2.x / len2, nl2.y / len2, 0.0, d2 / len2)


func _child_xform() -> Projection:
	if is_3d:
		return Projection((node as Node3D).transform)
	var t2: Transform2D = (node as Node2D).transform
	return Projection(Transform3D(Basis(Vector3(t2.x.x, t2.x.y, 0.0), Vector3(t2.y.x, t2.y.y, 0.0), Vector3(0.0, 0.0, 1.0)), Vector3(t2.origin.x, t2.origin.y, 0.0)))


func _anchor_frame(t: float) -> void:
	var start := float(def.get("start", 0.0))
	var window := float(motion.get("window", 0.0))
	var lo: float = t - max_life - 1.0 / float(anchor_path.rate)
	if not (continuous and def.get("prewarm", false)):
		lo = maxf(lo, 0.0)
	var hi := maxf(minf(t, window), lo)
	anchor_path.update(ctx.anchors, start + lo, start + hi)
	var baked := Projection()
	var live := Projection()
	if is_3d:
		var host_xf: Transform3D = (ctx.host as Node3D).global_transform if ctx.host is Node3D and ctx.host.is_inside_tree() else Transform3D.IDENTITY
		var node_xf: Transform3D = (node as Node3D).global_transform if node.is_inside_tree() else (node as Node3D).transform
		var turn := Transform3D((host_xf.affine_inverse() * node_xf).basis.inverse(), Vector3.ZERO)
		baked = Projection(turn)
		live = Projection(turn * host_xf.affine_inverse())
	else:
		var host2: Transform2D = (ctx.host as Node2D).global_transform if ctx.host is Node2D and ctx.host.is_inside_tree() else Transform2D.IDENTITY
		var node2: Transform2D = (node as Node2D).global_transform if node.is_inside_tree() else (node as Node2D).transform
		var rel2 := host2.affine_inverse() * node2
		var turn2 := Transform2D(rel2.x, rel2.y, Vector2.ZERO).affine_inverse()
		baked = _projection_2d(turn2)
		live = _projection_2d(turn2 * host2.affine_inverse())
	material.set_shader_parameter("u_anchor_baked", baked)
	material.set_shader_parameter("u_anchor_live", live)


static func _projection_2d(t2: Transform2D) -> Projection:
	return Projection(Transform3D(Basis(Vector3(t2.x.x, t2.x.y, 0.0), Vector3(t2.y.x, t2.y.y, 0.0), Vector3(0.0, 0.0, 1.0)), Vector3(t2.origin.x, t2.origin.y, 0.0)))


func _instance() -> float:
	var n := int(ctx.host.get_meta("mvfx_seed", 0)) if ctx.host != null else 0
	return 0.0 if n == 0 else fposmod(float(n) * 0.6180339887498949, 1.0) * 97.0


# What the shader needs to drive this burst on the GPU (a ProjectBase fork change), or {} if it can't: 3D, a plain time
# (core.gpu_allowed), not following, spanning, emitting from an anchor or leaving a wake, no parent or children, no sustain
# mode, no position, rotation or scale curve, and its emission and opacity plain numbers or curves of them.
func _burst_gpu_options() -> Dictionary:
	if not is_3d or not ctx.gpu_allowed() or parent_layer != null or orphan or anchor_path != null or leaves_behind():
		return {}
	if sustain_mode != "" or _children_life > 0.0 or def.has("follow") or def.has("span") or def.has("_style"):
		return {}
	for k in ["position", "rotation", "scale"]:
		if Values.is_curve(def.get(k)):
			return {}
	for k in ["emission", "opacity"]:
		if def.has(k) and not Compiler.gpu_value_ok(def[k]):
			return {}
	var looping: bool = continuous and ctx.spec.get("loop", false)
	return {"start": float(def.get("start", 0.0)), "life": float(def.get("life", 0.0)), "tail": tail(), "looping": looping,
		"duration": ctx.duration(), "end": ctx._end, "opacity": def.get("opacity", 1), "emission": def.get("emission", 2),
		"sustain": ctx.gpu_sustain()}


# The burst's shader with its clock, emission and opacity worked out on the GPU instead of set each frame.
func _gpu_shader_code(code: String, gpu_options: Dictionary) -> String:
	var clock := Compiler.gpu_clock_expr(gpu_options)
	var head := Compiler.gpu_time_code(gpu_options)
	head += Compiler._value_function("mvfx_emission_at", "float", gpu_options.emission) + "\n"
	head += "uniform float u_emission_k = 1.0;\n"
	head += "#define u_t %s\n" % clock
	head += "#define u_emission (mvfx_emission_at(mvfx_u()) * u_emission_k)\n"
	head += "#define u_opacity (mvfx_opacity_at(mvfx_u()) * mvfx_alive())\n"
	# Matched without line endings: the shader text keeps the source file's (CRLF on a Windows checkout).
	code = code.replace("uniform float u_emission = 1.0;", "").replace("uniform float u_opacity = 1.0;", "")
	return code.replace("uniform float u_t;", head)


func gpu_sync(origin: float, base: float, rate: float, fps: float, phase: float) -> void:
	var n := node as GeometryInstance3D
	n.set_instance_shader_parameter(&"u_clock_origin", origin)
	n.set_instance_shader_parameter(&"u_time_base", base)
	n.set_instance_shader_parameter(&"u_clock_rate", rate)
	n.set_instance_shader_parameter(&"u_clock_fps", fps)
	n.set_instance_shader_parameter(&"u_clock_phase", phase)
	if ctx.sustained:
		n.set_instance_shader_parameter(&"u_sustain_passes", float(ctx.passes))


## A GPU-driven burst still needs its gravity turned into its own space when the effect turns (it follows a pawn's facing).
func gpu_refresh() -> void:
	if _gravity == Vector3.ZERO or not (node as Node3D).is_inside_tree():
		return
	frame_gravity = (node as Node3D).global_transform.basis.inverse() * _gravity
	_put("u_gravity", frame_gravity)


func apply(u: float, time: float, abs_time: float) -> void:
	if gpu:
		# Placed once: everything but its clock, emission and opacity, which its shader keeps.
		_place(0.0)
		gpu_refresh()
		_put("u_ground", _ground_plane())
		_put("u_instance_seed", _instance())
		_put("u_origin", origin)
		_put("u_emission_k", float(ctx.style.get("emission_scale", 1.0)))
		return
	if parent_layer == null and float(def.get("life", 0.0)) <= 0.0 and _children_life > 0.0:
		u = Style.warp(clampf(time / max_life, 0.0, 1.0), ctx.style)
	_place(clampf(u, 0.0, 1.0))
	if leaves_behind():
		_put("u_behind_now", _position_at(clampf(u, 0.0, 1.0)))
		if is_3d:
			_put("u_behind_inv", (node as Node3D).transform.basis.inverse())
		else:
			var inv2: Transform2D = (node as Node2D).transform.affine_inverse()
			_put("u_behind_inv", Basis(Vector3(inv2.x.x, inv2.x.y, 0.0), Vector3(inv2.y.x, inv2.y.y, 0.0), Vector3(0.0, 0.0, 1.0)))
	if def.has("span") and def["span"].get("stretch", false):
		var es: Vector3 = motion.get("emit_size", Vector3.ZERO)
		frame_emit_size = Vector3(es.x * span_length, es.y, es.z)
		_put("u_emit_size", frame_emit_size)
	if is_3d:
		frame_gravity = (node as Node3D).global_transform.basis.inverse() * _gravity
	else:
		var g2: Vector2 = (node as Node2D).global_transform.affine_inverse().basis_xform(Vector2(_gravity.x, _gravity.y))
		frame_gravity = Vector3(g2.x, g2.y, 0.0)
	frame_ground = _ground_plane()
	var instance := _instance()
	_put("u_gravity", frame_gravity)
	_put("u_ground", frame_ground)
	_put("u_instance_seed", instance)
	_put("u_origin", origin)
	if parent_layer != null:
		_put("p_gravity", parent_layer.frame_gravity)
		_put("p_ground", parent_layer.frame_ground)
		_put("p_instance_seed", instance)
		_put("p_origin", parent_layer.origin)
		if parent_layer.frame_emit_size != null:
			_put("p_emit_size", parent_layer.frame_emit_size)
		_put("u_child_xform", _child_xform())
	var looping: bool = continuous and ctx.spec.get("loop", false)
	var clock := abs_time if (looping or sustain_mode in ["unrolled", "stretched", "passes"]) else time
	if anchor_path != null:
		_anchor_frame(clock)
	_put("u_t", clock)
	if sustain_mode == "stretched":
		_put("u_window", float(motion.get("window", 0.0)) + ctx.sustain_extra())
		if parent_layer != null:
			_put("p_window", float(parent_layer.motion.get("window", 0.0)) + ctx.sustain_extra())
	elif sustain_mode == "passes":
		_put("u_pass", Vector4(float(ctx.sustain_plan["length"]), float(pass_gens), float(ctx.passes) if ctx.passes > 0 else 1.0e9, 1.0))
	_put("u_emission", Values.f(def.get("emission", 2), clampf(u, 0.0, 1.0)) * float(ctx.style.get("emission_scale", 1.0)))
	_put("u_opacity", Values.f(def.get("opacity", 1), clampf(u, 0.0, 1.0)))


var _last: Dictionary = {}


func _put(name: String, value) -> void:
	if _last.has(name) and _last[name] == value:
		return
	_last[name] = value
	material.set_shader_parameter(name, value)
