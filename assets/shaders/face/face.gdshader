// Written by Claude (claude-fable-5-2), 2026-12-04. History: assets/scripts/face/CHANGELOG.md.
// The layered 2D face on a base head: two-tone skin from a face shadow map, then the eye whites, irises, catchlights,
// eye lines, brows and mouth as separate layers, each one shape out of a texture array. FaceAnimator sets the
// per-character values (instance uniforms). Design: docs/art/SHADER_FACE_V2_PROPOSAL.md.
// The mesh needs: UV (the shadow and normal maps), UV2 (the face layout, origin top left), and vertex colour
// red = how far the point faces forward at rest, green = ears (lit by the real light), blue = outline width.
shader_type spatial;
render_mode specular_disabled;

// The head's own maps. A head with no shadow map splits light from shadow by where each point is round the head's
// middle (as if the head were a ball), which is smooth everywhere and also right for the back of the head.
uniform float use_shadow_map = 1.0;
uniform vec3 head_centre;                   // model space
uniform sampler2D shadow_map : hint_default_white, filter_linear, repeat_disable; // red: light from her left, green: from her right
uniform sampler2D ear_normal_map : hint_normal, filter_linear_mipmap;
// The face set's layers. Left side's shapes first in each array, then the right's.
uniform sampler2DArray eye_white : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray eye_line : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray brow : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray mouth : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray iris : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray catchlight : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// Where each part sits in the face layout (0..1, origin top left): x, y, width, height.
uniform vec4 eye_l_box;
uniform vec4 eye_r_box;
uniform vec4 brow_l_box;
uniform vec4 brow_r_box;
uniform vec4 mouth_box;
uniform vec2 iris_l_centre;
uniform vec2 iris_r_centre;
uniform float iris_size = 0.25;
uniform float eye_shape_count = 7.0;
uniform float brow_shape_count = 4.0;

uniform vec3 skin_colour : source_color = vec3(0.969, 0.882, 0.847);
uniform vec3 skin_shadow_colour : source_color = vec3(0.851, 0.690, 0.659);
uniform vec3 line_colour : source_color = vec3(0.165, 0.078, 0.078);
uniform float shadow_edge = 0.004;          // softness of the skin's light-to-shadow split, in the map's units
uniform float ear_split = 0.12;             // where the ears' real light splits
uniform float receive_shadows = 0.0;        // 1: cast shadows (hair, a hat) darken the face too
uniform float local_light = 0.35;           // how much omni and spot lights add, flat
uniform float catchlight_glow = 0.6;        // the catchlight stays this bright in shadow
uniform vec4 nose_zone = vec4(0.5, 0.459, 0.078, 0.073); // layout centre x, y, half width, half height
uniform float nose_line_at = 0.62;
uniform vec2 nose_line_until = vec2(0.75, 0.95); // the head's turn from the camera (radians) over which the nose's line fades out
uniform vec2 nose_tip = vec2(0.5, 0.491);    // layout
uniform float nose_shadow = 1.0;            // 0..1: the drawn shadow beside the nose, on the side away from the light
uniform vec2 nose_shadow_size = vec2(0.034, 0.075); // layout: its width at the tip when the light is far round, and its height
uniform vec2 nose_shadow_grows = vec2(0.04, 0.3);   // the light's place round the head (0..1) where it starts, and where it is full
uniform vec3 nose_under = vec3(0.016, 0.006, 0.011); // a small shadow under the tip: half width, half height, how far below
uniform float nose_calm = 1.0;              // 0..1: how far the nose's own baked shadows are smoothed away
uniform float nose_calm_reach = 2.2;        // the smoothed area, in nose zones
uniform float face_half_width = 0.33;       // the face's half width in the layout, for the smoothed split

// How the drawn parts are placed as the head turns away from the camera. 0: on the surface, as projected from the front.
// 1 (prototype): each part's projection turns part of the way toward the camera, and side-view shapes take over in profile.
// 2 (prototype): each part faces the camera like a billboard pinned to its place on the head, with a drawn view per band of
// angles (front, quarter, side).
uniform int view_mode = 0;
uniform vec3 eye_l_anchor;                  // model space: where each part's middle sits on the head
uniform vec3 eye_r_anchor;
uniform vec3 mouth_anchor;
uniform float layout_per_metre = 5.0;
uniform sampler2DArray side_parts : source_color, filter_linear_mipmap_anisotropic, repeat_disable; // eye open, eye shut, mouth closed, mouth open; seen from her left
uniform float has_side = 0.0;
uniform float side_size = 0.32;             // a side shape's image width in the layout
uniform vec2 side_eye_shift = vec2(0.02, 0.0);    // layout: the side eye's place from the eye's anchor (x = toward the back of the head)
uniform float near_eye_follow = 0.75;       // mode 1: how far each part's projection turns with the camera (0 = stays on the surface)
uniform float far_eye_follow = 0.25;
uniform float mouth_follow = 0.5;
uniform float follow_limit = 0.9;           // radians
uniform float mouth_slide = 0.03;           // layout: the mouth slides toward the near cheek by this at a full side view
uniform vec2 side_band = vec2(1.07, 1.09);  // mode 1: the turn (radians) where side shapes start to take over, and where they have
uniform float quarter_from = 0.38;          // mode 2: the turn where the quarter view takes over
uniform float side_from = 1.01;             // mode 2: the turn where the side view takes over
uniform float band_blend = 0.05;            // mode 2: half the width of the change between views
uniform float quarter_far_squash = 0.6;     // mode 2: the far eye's width in the quarter view

// Per character, per frame (FaceAnimator).
instance uniform vec4 shape_indices = vec4(0.0);   // left eye, right eye, left brow, right brow
instance uniform float mouth_index = 0.0;
instance uniform vec4 gaze = vec4(0.0);            // iris offset in layout units: left eye xy, right eye xy
instance uniform float iris_scale = 1.0;
instance uniform vec3 brow_l_move = vec3(0.0);     // slide x, slide y (layout units), tilt (radians)
instance uniform vec3 brow_r_move = vec3(0.0);
instance uniform vec4 eye_l_place = vec4(1.0, 1.0, 0.0, 0.0); // the character's own placement: scale xy, offset xy
instance uniform vec4 eye_r_place = vec4(1.0, 1.0, 0.0, 0.0);
instance uniform vec4 mouth_place = vec4(1.0, 1.0, 0.0, 0.0);
instance uniform vec3 head_forward = vec3(0.0, 0.0, 1.0);     // world space
instance uniform vec3 head_left = vec3(1.0, 0.0, 0.0);
instance uniform vec3 side_layers = vec3(0.0, 0.0, 2.0);      // side shapes: for the left-drawn eye, the right-drawn eye, the mouth

varying float v_front;
varying float v_detail;
varying float v_real_light; // fragment to light: where the real light is used instead of the shadow map (the ears)
varying float v_calm;       // fragment to light: where the map's split is swapped for a smooth one (round the nose)
varying float v_across;     // fragment to light: how far round the face the point is, -0.5..0.5, + = her left

varying float v_round;      // fragment to light: where the point is round the head, -1..1, + = her left
varying vec2 v_layout;      // fragment to light: the point's place in the face layout
varying vec3 v_world;
varying vec3 v_world_normal;

void vertex() {
	v_front = COLOR.r;
	v_detail = COLOR.g;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// The direction a part is projected along: turned from the head's forward by yaw (toward her left) and pitch (up).
vec3 axis_at(float yaw, float pitch, vec3 forward, vec3 left, vec3 up) {
	return cos(pitch) * (sin(yaw) * left + cos(yaw) * forward) + sin(pitch) * up;
}

// A point's place in the layout when a part is projected along an axis from its anchor. mask: 1 where the surface faces
// along the axis and lies near the anchor's depth (so nothing lands on the ears or the back of the head).
vec2 project(vec3 at, vec3 normal, vec3 anchor, vec3 axis, vec3 up, vec2 centre, out float mask) {
	vec3 across = normalize(cross(up, axis));
	vec3 rise = cross(axis, across);
	vec3 p = at - anchor;
	mask = smoothstep(0.0, 0.25, dot(normal, axis)) * (1.0 - smoothstep(0.05, 0.08, abs(dot(p, axis))));
	return centre + vec2(dot(p, across), -dot(p, rise)) * layout_per_metre;
}

vec4 side_part(vec2 d, float size, float layer, float mirror) {
	vec2 p = vec2(d.x * mirror, d.y) / size + 0.5;
	vec4 c = texture(side_parts, vec3(p, layer));
	vec2 inside = step(vec2(0.0), p) * step(p, vec2(1.0));
	c.a *= inside.x * inside.y;
	return c;
}

// A part's layout position moved by the character's placement, about the part's own middle.
vec2 placed(vec2 uv, vec2 pivot, vec4 place) {
	return (uv - pivot - place.zw) / place.xy + pivot;
}

// One shape of one part: the layer's colour where uv falls in the part's box, clear elsewhere.
vec4 part(sampler2DArray tex, vec2 uv, vec4 box, float layer) {
	vec2 p = (uv - box.xy) / box.zw;
	vec4 c = texture(tex, vec3(p, layer));
	vec2 inside = step(vec2(0.0), p) * step(p, vec2(1.0));
	c.a *= inside.x * inside.y;
	return c;
}

vec2 brow_uv(vec2 uv, vec4 box, vec3 move) {
	vec2 pivot = box.xy + box.zw * 0.5;
	vec2 d = uv - pivot - move.xy;
	float s = sin(-move.z);
	float c = cos(-move.z);
	return pivot + vec2(d.x * c - d.y * s, d.x * s + d.y * c);
}

void eye(vec2 uv, vec4 box, vec2 centre, vec4 place, float layer, float side, vec2 look, inout vec3 colour, inout vec3 glow) {
	vec2 e = placed(uv, centre, place);
	vec4 white = part(eye_white, e, box, layer);
	colour = mix(colour, white.rgb, white.a);
	vec2 ip = (e - centre - look) / (iris_size * iris_scale) + 0.5;
	vec4 ir = texture(iris, vec3(ip, side));
	vec2 inside = step(vec2(0.0), ip) * step(ip, vec2(1.0));
	colour = mix(colour, ir.rgb, ir.a * inside.x * inside.y * white.a);
	vec4 shine = part(catchlight, e, box, side);
	float shine_a = shine.a * white.a;
	colour = mix(colour, shine.rgb, shine_a);
	glow += shine.rgb * shine_a;
	vec4 line = part(eye_line, e, box, layer);
	colour = mix(colour, line.rgb, line.a);
}

void fragment() {
	vec2 uv = UV2;
	vec3 colour = skin_colour;
	vec3 glow = vec3(0.0);
	// Where each part is looked up, and how much of it shows. On the surface (mode 0) the front projection would come
	// through on the ears and the back of the head, so the layers show only where the head faces forward at rest.
	vec2 uv_l = uv;
	vec2 uv_r = uv;
	vec2 uv_m = uv;
	float show_l = v_front;
	float show_r = v_front;
	float show_m = v_front;
	float side_show = 0.0;
	float turn = 0.0;
	vec3 forward = normalize(head_forward);
	vec3 left = normalize(head_left);
	vec3 up = normalize(cross(forward, left));
	vec3 anchor_l = (MODEL_MATRIX * vec4(eye_l_anchor, 1.0)).xyz;
	vec3 anchor_r = (MODEL_MATRIX * vec4(eye_r_anchor, 1.0)).xyz;
	vec3 anchor_m = (MODEL_MATRIX * vec4(mouth_anchor, 1.0)).xyz;
	vec3 to_camera = normalize(CAMERA_POSITION_WORLD - ((anchor_l + anchor_r) * 0.5 - forward * 0.08));
	turn = atan(dot(to_camera, left), dot(to_camera, forward)); // + = the camera is on her left
	float lift = asin(clamp(dot(to_camera, up), -1.0, 1.0));
	if (view_mode != 0) {
		float on_l_side = smoothstep(-0.25, 0.25, -turn); // 1: the camera is on the left-drawn eye's side (her right)
		float follow_l = 1.0;
		float follow_r = 1.0;
		float follow_m = 1.0;
		float follow_lift = 1.0;
		float limit = 1.57;
		if (view_mode == 1) {
			follow_l = mix(far_eye_follow, near_eye_follow, on_l_side);
			follow_r = mix(near_eye_follow, far_eye_follow, on_l_side);
			follow_m = mouth_follow;
			follow_lift = 0.3;
			limit = follow_limit;
		}
		uv_l = project(v_world, normalize(v_world_normal), anchor_l, axis_at(clamp(turn * follow_l, -limit, limit), lift * follow_lift, forward, left, up), up, iris_l_centre + eye_l_place.zw, show_l);
		uv_r = project(v_world, normalize(v_world_normal), anchor_r, axis_at(clamp(turn * follow_r, -limit, limit), lift * follow_lift, forward, left, up), up, iris_r_centre + eye_r_place.zw, show_r);
		vec2 mouth_centre = mouth_box.xy + mouth_box.zw * 0.5 + mouth_place.zw;
		uv_m = project(v_world, normalize(v_world_normal), anchor_m, axis_at(clamp(turn * follow_m, -limit, limit), lift * follow_lift, forward, left, up), up, mouth_centre, show_m);
		if (view_mode == 1) {
			uv_m.x -= mouth_slide * sin(turn);
			side_show = smoothstep(side_band.x, side_band.y, abs(turn)) * has_side;
		} else {
			// One drawn view per band of angles. The quarter view here is made from the front shapes (the far eye
			// narrower, the mouth narrower and nearer the near cheek); an artist would draw it.
			float quarter = smoothstep(quarter_from - band_blend, quarter_from + band_blend, abs(turn));
			side_show = smoothstep(side_from - band_blend, side_from + band_blend, abs(turn)) * has_side;
			float far_width = mix(1.0, quarter_far_squash, quarter);
			vec2 pivot_l = iris_l_centre + eye_l_place.zw;
			vec2 pivot_r = iris_r_centre + eye_r_place.zw;
			if (turn > 0.0) {
				uv_l.x = pivot_l.x + (uv_l.x - pivot_l.x) / far_width;
			} else {
				uv_r.x = pivot_r.x + (uv_r.x - pivot_r.x) / far_width;
			}
			uv_m.x = mouth_centre.x + (uv_m.x - mouth_centre.x) / mix(1.0, 0.85, quarter) - mouth_slide * 0.7 * quarter * sign(turn);
		}
		show_l *= 1.0 - side_show;
		show_r *= 1.0 - side_show;
		show_m *= 1.0 - side_show;
	}
	vec3 face = colour;
	vec3 before = face;
	vec3 glow_before = glow;
	eye(uv_l, eye_l_box, iris_l_centre, eye_l_place, shape_indices.x, 0.0, gaze.xy, face, glow);
	vec4 bl = part(brow, brow_uv(placed(uv_l, iris_l_centre, eye_l_place), brow_l_box, brow_l_move), brow_l_box, shape_indices.z);
	face = mix(face, bl.rgb, bl.a);
	face = mix(before, face, show_l);
	glow = mix(glow_before, glow, show_l);
	before = face;
	glow_before = glow;
	eye(uv_r, eye_r_box, iris_r_centre, eye_r_place, shape_indices.y + eye_shape_count, 1.0, gaze.zw, face, glow);
	vec4 br = part(brow, brow_uv(placed(uv_r, iris_r_centre, eye_r_place), brow_r_box, brow_r_move), brow_r_box, shape_indices.w + brow_shape_count);
	face = mix(face, br.rgb, br.a);
	face = mix(before, face, show_r);
	glow = mix(glow_before, glow, show_r);
	vec4 m = part(mouth, placed(uv_m, mouth_box.xy + mouth_box.zw * 0.5, mouth_place), mouth_box, mouth_index);
	face = mix(face, m.rgb, m.a * show_m);
	if (side_show > 0.0) {
		// The side view: one eye and the mouth as drawn in profile, facing the camera at the near eye's and the mouth's places.
		float mirror = turn > 0.0 ? 1.0 : -1.0; // the shapes are drawn as seen from her left
		vec3 side_axis = axis_at(clamp(turn, -1.57, 1.57), lift * (view_mode == 1 ? 0.3 : 1.0), forward, left, up);
		float mask;
		vec2 d = project(v_world, normalize(v_world_normal), turn > 0.0 ? anchor_r : anchor_l, side_axis, up, vec2(0.0), mask) - side_eye_shift * vec2(mirror, 1.0);
		vec4 side_eye = side_part(d, side_size * eye_r_place.x, turn > 0.0 ? side_layers.y : side_layers.x, mirror);
		face = mix(face, side_eye.rgb, side_eye.a * mask * side_show);
		d = project(v_world, normalize(v_world_normal), anchor_m, side_axis, up, vec2(0.0), mask);
		vec4 side_mouth = side_part(d, side_size * mouth_place.x, side_layers.z, mirror);
		face = mix(face, side_mouth.rgb, side_mouth.a * mask * side_show);
	}
	colour = face;
	float front = v_front;

	// The nose reads by its shadow (in the shadow map) and by a line where its side turns away from the camera.
	float in_nose = 1.0 - smoothstep(0.85, 1.0, length((uv - nose_zone.xy) / nose_zone.zw));
	float turned = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	// Toward profile the whole nose is turned away and the line would fill it: the outline draws the nose there instead.
	float nose_line = smoothstep(nose_line_at, nose_line_at + 0.04, turned) * in_nose * front
			* (1.0 - smoothstep(nose_line_until.x, nose_line_until.y, abs(turn)));
	colour = mix(colour, line_colour, nose_line);

	// A split blended between two sources smears, so each point takes one source whole.
	float near_nose = 1.0 - smoothstep(0.6, 1.0, length((uv - nose_zone.xy) / (nose_zone.zw * nose_calm_reach)));
	// The nose and the skin under it never take the real light: its small faces would show as blobs.
	v_real_light = step(0.5, v_detail) * (1.0 - step(0.001, near_nose));
	// REFACTOR: the computed map's nose shadows are ragged blobs; a painted shadow mask replaces this smoothing.
	v_calm = near_nose * nose_calm; // not scaled by front: the nose's own sides don't face forward
	v_layout = uv;
	vec3 from_centre = v_world - (MODEL_MATRIX * vec4(head_centre, 1.0)).xyz;
	v_round = atan(dot(from_centre, left), dot(from_centre, forward)) / PI;
	v_across = asin(clamp((uv.x - 0.5) / face_half_width, -1.0, 1.0)) / PI;
	ALBEDO = colour;
	EMISSION = glow * catchlight_glow;
	ROUGHNESS = 1.0;
	NORMAL_MAP = texture(ear_normal_map, UV).rgb;
	NORMAL_MAP_DEPTH = v_real_light; // the skin of the face keeps its smooth normal, so nothing can blotch it
}

void light() {
	vec3 tint = skin_shadow_colour / max(skin_colour, vec3(0.001));
	if (LIGHT_IS_DIRECTIONAL) {
		// The split comes from the light's direction round the head, not from the surface: the map holds, for each
		// point, how far round to either side the light can go before the point falls into shadow.
		vec3 to_light = (INV_VIEW_MATRIX * vec4(LIGHT, 0.0)).xyz;
		float round_head = atan(dot(to_light, head_left), dot(to_light, head_forward) + 0.0001) / PI; // -1..1, + = from her left
		vec4 map = texture(shadow_map, UV);
		float reach = round_head > 0.0 ? map.r : map.g;
		reach = mix(reach, 0.5 + sign(round_head) * v_across, v_calm);
		float lit = smoothstep(-shadow_edge, shadow_edge, reach - abs(round_head));
		float real = smoothstep(ear_split - 0.01, ear_split + 0.01, dot(NORMAL, LIGHT));
		if (use_shadow_map < 0.5) {
			float apart = mod(v_round - round_head + 1.0, 2.0) - 1.0; // the shorter way round, -1..1
			lit = smoothstep(-shadow_edge, shadow_edge, 0.5 - abs(apart));
		}
		// The nose's shadow is drawn, not computed: a wedge beside the nose on the side away from the light, wider the
		// further round the light is, and a small mark under the tip.
		vec2 from_tip = v_layout - nose_tip;
		float away = -sign(round_head) * from_tip.x; // + = on the side the shadow falls
		float down = clamp((from_tip.y + nose_shadow_size.y) / nose_shadow_size.y, 0.0, 1.0); // 0 at the bridge, 1 at the tip
		float width = nose_shadow_size.x * down * smoothstep(nose_shadow_grows.x, nose_shadow_grows.y, abs(round_head));
		float wedge = smoothstep(0.0, 0.002, away) * (1.0 - smoothstep(width - 0.002, width, away))
				* step(-nose_shadow_size.y, from_tip.y) * (1.0 - smoothstep(0.0, 0.004, from_tip.y)) * step(0.002, width);
		float under = 1.0 - smoothstep(0.8, 1.0, length((from_tip - vec2(0.0, nose_under.z)) / nose_under.xy));
		lit *= 1.0 - max(wedge, under) * nose_shadow * v_front;
		// Ears take the real light whole. A sculpted nose (on the face's front) only takes its shadow: it never shows lit on a face in shadow.
		lit = mix(lit, mix(real, min(lit, real), step(0.5, v_front)), v_real_light);
		lit *= mix(1.0, smoothstep(0.45, 0.55, ATTENUATION), receive_shadows);
		DIFFUSE_LIGHT += LIGHT_COLOR / PI * mix(tint, vec3(1.0), lit);
	} else {
		DIFFUSE_LIGHT += LIGHT_COLOR / PI * ATTENUATION * local_light;
	}
}
