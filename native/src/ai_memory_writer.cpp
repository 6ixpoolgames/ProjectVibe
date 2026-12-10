// Written by Claude (claude-opus-5-5), 2026-11-29. History: native/CHANGELOG.md.
// AIMemoryWriter: described in ai_memory_writer.h. Every rule here mirrors AIMemory.apply and SightSense's full pass
// (full_pass_prepared, _sense_one, _clear_line, AISenseBase.is_foe); a change to one goes in the other.
#include "ai_memory_writer.h"

#include "ai_fact_table.h"
#include "ai_sensing_job.h"
#include "deterministic_random.h"
#include "fade_math.h"
#include "sight_geometry.h"

#include <godot_cpp/classes/character_body3d.hpp>
#include <godot_cpp/classes/collision_object3d.hpp>
#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/classes/physics_direct_space_state3d.hpp>
#include <godot_cpp/classes/world3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/typed_array.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <algorithm>
#include <cmath>
#include <map>
#include <utility>

using namespace godot;

namespace {

// The team attitude table's copy: (team, other team) -> (floor, cap).
std::map<std::pair<int64_t, int64_t>, std::pair<double, double>> &attitudes() {
	static std::map<std::pair<int64_t, int64_t>, std::pair<double, double>> table;
	return table;
}

// Pawn.dead, which the Death ability keeps equal to Pawn.is_dead(): a property read, cheaper than calling is_dead().
bool is_dead(Object *entity, const StringName &dead_name) {
	return bool(entity->get(dead_name));
}

// Godot's clampf(value, 0, 1).
inline double clamp_unit(double value) {
	return value < 0.0 ? 0.0 : (value > 1.0 ? 1.0 : value);
}

// What a hearing pass returns when it heard nothing: [no new entry, none became certain].
Array nothing_heard() {
	Array nothing;
	nothing.push_back(false);
	nothing.push_back(Array());
	return nothing;
}

uint32_t layer_of(Object *node) {
	CollisionObject3D *body = Object::cast_to<CollisionObject3D>(node);
	return body ? body->get_collision_layer() : 0;
}

} // namespace

AIMemoryWriter::AIMemoryWriter() {
	_ray.instantiate();
}

void AIMemoryWriter::set_team_attitudes(const PackedInt64Array &teams, const PackedFloat64Array &floors, const PackedFloat64Array &caps) {
	attitudes().clear();
	for (int64_t i = 0; i < floors.size() && i < caps.size() && 2 * i + 1 < teams.size(); ++i) {
		attitudes()[{ teams[2 * i], teams[2 * i + 1] }] = { floors[i], caps[i] };
	}
}

double AIMemoryWriter::hostility_floor(int64_t team, int64_t other_team) {
	auto found = attitudes().find({ team, other_team });
	return found != attitudes().end() ? found->second.first : (team == other_team ? 0.0 : 1.0);
}

double AIMemoryWriter::hostility_cap(int64_t team, int64_t other_team) {
	auto found = attitudes().find({ team, other_team });
	return found != attitudes().end() ? found->second.second : (team == other_team ? 0.0 : 1.0);
}

bool AIMemoryWriter::setup(Object *table, Object *observer) {
	_table = Ref<AIFactTable>(Object::cast_to<AIFactTable>(table));
	_observer = observer ? observer->get_instance_id() : 0;
	if (_table.is_null()) {
		return false;
	}
	_awareness = _table->column_index("awareness");
	_certainty = _table->column_index("certainty");
	_last_known = _table->column_index("last_known");
	_last_seen = _table->column_index("last_seen");
	_last_checked = _table->column_index("last_checked");
	_in_view = _table->column_index("in_view_until");
	_hostility = _table->column_index("hostility");
	_disposition_floor = _table->column_index("disposition_floor");
	_disposition_cap = _table->column_index("disposition_cap");
	const int64_t needed[] = { _awareness, _certainty, _last_known, _last_seen, _last_checked, _in_view, _hostility,
		_disposition_floor, _disposition_cap };
	for (int64_t column : needed) {
		if (column < 0) {
			UtilityFunctions::push_warning("AIMemoryWriter: the table hasn't got memory's columns; it writes nothing.");
			_table.unref();
			return false;
		}
	}
	return true;
}

Array AIMemoryWriter::apply(Object *batch, int64_t tick, int64_t continuous_ticks, int64_t observer_team, bool has_team) {
	_stimuli.clear();
	_missed.clear();
	if (batch != nullptr) {
		const PackedInt64Array entities = batch->get("entities");
		const PackedInt64Array ids = batch->get("instance_ids");
		const PackedFloat32Array awareness = batch->get("awareness_gains");
		const PackedFloat32Array certainty = batch->get("certainty_gains");
		const PackedVector3Array positions = batch->get("positions");
		const PackedByteArray seen = batch->get("seen");
		const PackedFloat32Array hostility = batch->get("hostility_gains");
		const Array labels = batch->get("labels");
		const PackedInt64Array teams = batch->get("teams");
		const PackedByteArray team_known = batch->get("team_known");
		const PackedInt64Array missed = batch->get("missed");
		// The batch's lists go together, one entry per entity: a short one is a broken batch, not one to read past.
		const int64_t count = entities.size();
		ERR_FAIL_COND_V_MSG(ids.size() < count || awareness.size() < count || certainty.size() < count || positions.size() < count ||
						seen.size() < count || hostility.size() < count || labels.size() < count,
				Array(), "AIMemoryWriter.apply: the batch's lists are shorter than its entities.");
		for (int64_t i = 0; i < count; ++i) {
			Stimulus stimulus;
			stimulus.entity = entities[i];
			stimulus.instance_id = ids[i];
			stimulus.awareness = awareness[i];
			stimulus.certainty = certainty[i];
			stimulus.position = positions[i];
			stimulus.seen = seen[i] != 0;
			stimulus.hostility = hostility[i];
			stimulus.label = labels[i];
			stimulus.has_team = i < team_known.size() && team_known[i] != 0;
			stimulus.team = i < teams.size() ? teams[i] : 0;
			_stimuli.push_back(stimulus);
		}
		for (int64_t i = 0; i < missed.size(); ++i) {
			_missed.push_back(missed[i]);
		}
	}
	return apply_stimuli(tick, continuous_ticks, observer_team, has_team);
}

Array AIMemoryWriter::apply_sight(Object *job_object, const PackedFloat64Array &settings, int64_t notices, Object *geometry, int64_t tick,
		int64_t continuous_ticks, int64_t observer_team) {
	sight_rules::Settings sight;
	if (!sight.read(settings) || !collect_sight(Object::cast_to<AISensingJob>(job_object), sight, notices, geometry, tick, observer_team)) {
		return Array();
	}
	return apply_stimuli(tick, continuous_ticks, observer_team, true);
}

// apply_sight's search: what it saw into _stimuli and _missed. False (nothing collected) without a job result for this pawn and tick.
bool AIMemoryWriter::collect_sight(AISensingJob *job, const sight_rules::Settings &sight, int64_t notices, Object *geometry, int64_t tick,
		int64_t observer_team) {
	Node3D *observer = Object::cast_to<Node3D>(ObjectDB::get_instance(_observer));
	if (job == nullptr || observer == nullptr || !observer->is_inside_tree() || _table.is_null()) {
		return false;
	}
	int64_t count = 0;
	Vector3 eye;
	const AISensingJob::Candidate *candidates = job->take(observer, tick, count, eye);
	if (candidates == nullptr) {
		return false;
	}
	_stimuli.clear();
	_missed.clear();
	PhysicsDirectSpaceState3D *space = nullptr;
	for (int64_t c = 0; c < count; ++c) {
		const AISensingJob::Candidate &candidate = candidates[c];
		Node3D *target = Object::cast_to<Node3D>(ObjectDB::get_instance(candidate.id));
		int64_t team = 0;
		// The checks SightSense makes before visibility: the job only knew the table, not whether a pawn has died or left.
		if (!may_see(observer, target, notices, observer_team, team)) {
			continue;
		}
		// The entity number is the table's key, the same as EntityNumber.of, without a call into GDScript.
		sense_one(observer, target, candidate.key, team, sight, eye, candidate.aim, candidate.position, candidate.visibility, candidate.ray,
				geometry, space, tick);
	}
	return true;
}

Array AIMemoryWriter::refresh_sight(Object *target_object, int64_t entity, double eye_yaw, const PackedFloat64Array &settings,
		int64_t notices, double detectability, Object *geometry, int64_t tick, int64_t continuous_ticks, int64_t observer_team) {
	sight_rules::Settings sight;
	if (!sight.read(settings) || !collect_refresh(Object::cast_to<Node3D>(target_object), entity, eye_yaw, sight, notices, detectability,
				geometry, tick, observer_team)) {
		return Array();
	}
	return apply_stimuli(tick, continuous_ticks, observer_team, true);
}

// refresh_sight's check: what it saw into _stimuli and _missed. False (nothing collected) if the observer or the table isn't there.
bool AIMemoryWriter::collect_refresh(Node3D *target, int64_t entity, double eye_yaw, const sight_rules::Settings &sight, int64_t notices,
		double detectability, Object *geometry, int64_t tick, int64_t observer_team) {
	Node3D *observer = Object::cast_to<Node3D>(ObjectDB::get_instance(_observer));
	if (observer == nullptr || !observer->is_inside_tree() || _table.is_null()) {
		return false;
	}
	_stimuli.clear();
	_missed.clear();
	if (SightGeometry *lines = Object::cast_to<SightGeometry>(geometry)) {
		lines->sync(tick); // bodies added or moved since the last pass; nothing to do most ticks
	}
	int64_t team = 0;
	if (may_see(observer, target, notices, observer_team, team)) {
		// SightSense._check_all for one target: its eyes and aim as the full pass works them out, then visibility (sight_rules).
		const Vector3 eye = observer->get_global_position() + Vector3(0.0, sight.eye_height, 0.0);
		const Vector3 position = target->get_global_position();
		const Vector3 aim = position + Vector3(0.0, sight.target_height, 0.0);
		const double visibility = sight_rules::visibility(sight, eye, sight_rules::facing_from_yaw(eye_yaw), aim, detectability);
		PhysicsDirectSpaceState3D *space = nullptr;
		sense_one(observer, target, entity, team, sight, eye, aim, position, visibility, -1, geometry, space, tick);
	}
	return true;
}

// The checks SightSense._check_all makes before looking: alive, in the tree, a foe by `notices` (AISenseBase.is_foe: hostile from the
// start, or, NOT_FRIENDLY, anyone it isn't friendly with), and AIStimulusSource.can_be_seen. team: the target's, when it passes.
bool AIMemoryWriter::may_see(Node3D *observer, Node3D *target, int64_t notices, int64_t observer_team, int64_t &team) {
	if (target == nullptr || target == observer || !target->is_inside_tree() || is_dead(target, _names.dead)) {
		return false;
	}
	team = int64_t(target->get(_names.team));
	const bool foe = notices == NOT_FRIENDLY ? hostility_cap(observer_team, team) > 0.0 : hostility_floor(observer_team, team) >= 1.0;
	if (!foe) {
		return false;
	}
	Node *source = target->get_node_or_null(_names.source_path);
	return source == nullptr || bool(source->get(_names.seen));
}

// SightSense._sense_one: seen if it's visible at all, some ticks have passed since its last check, and the line is clear (ray: the
// job's answer, 0 clear, 1 blocked; -1 tests it here). Seen, a stimulus of fill rate × ticks × visibility; not, a miss.
void AIMemoryWriter::sense_one(Node3D *observer, Node3D *target, int64_t entity, int64_t team, const sight_rules::Settings &sight,
		const Vector3 &eye, const Vector3 &aim, const Vector3 &position, double visibility, int64_t ray, Object *geometry,
		PhysicsDirectSpaceState3D *&space, int64_t tick) {
	const int64_t row = _table->row_of(entity);
	const int64_t checked = row >= 0 ? _table->ticks_at(row, _last_checked) : 0;
	const int64_t since = row >= 0 ? tick - checked : sight.sense_interval;
	const int64_t ticks = std::clamp<int64_t>(since, 0, sight.max_gain_ticks);
	bool seen = false;
	// The ray is the expensive part, so it's only cast when the target could be seen at all.
	if (visibility > 0.0 && ticks > 0) {
		seen = ray >= 0 ? ray == 0 : clear_line(observer, target, eye, aim, sight.blocking_mask, geometry, space);
	}
	if (!seen) {
		_missed.push_back(entity);
		return;
	}
	Stimulus stimulus;
	stimulus.entity = entity;
	stimulus.instance_id = int64_t(target->get_instance_id());
	// As the batch's PackedFloat32Array rounds it.
	stimulus.awareness = float(sight.fill_rate * double(ticks) * visibility);
	stimulus.certainty = stimulus.awareness;
	stimulus.position = position;
	stimulus.seen = true;
	stimulus.has_team = true;
	stimulus.team = team;
	_stimuli.push_back(stimulus);
}

Array AIMemoryWriter::apply_hearing(const Array &candidates, const PackedInt64Array &noise_ids, const PackedVector3Array &noise_positions,
		const PackedFloat64Array &noise_loudness, const PackedInt64Array &noise_numbers, const PackedInt64Array &noise_teams,
		const PackedByteArray &noise_team_known, const PackedFloat64Array &hearing, int64_t notices, int64_t from_tick, int64_t tick,
		int64_t salt, int64_t seed, int64_t observer_entity, int64_t rate, int64_t continuous_ticks, int64_t observer_team) {
	Node3D *observer = Object::cast_to<Node3D>(ObjectDB::get_instance(_observer));
	if (observer == nullptr || _table.is_null() || hearing.size() < 4) {
		return nothing_heard();
	}
	_stimuli.clear();
	_missed.clear();
	for (int64_t c = 0; c < candidates.size(); ++c) {
		Object *object = candidates[c];
		Node3D *candidate = Object::cast_to<Node3D>(object);
		if (candidate == nullptr || candidate == observer) {
			continue;
		}
		// -1: its entity number is asked of it (Pawn.entity_number(), a call into GDScript) only once its footsteps need it.
		hear_footsteps(observer, candidate, -1, notices, observer_team, from_tick, tick, rate, hearing.ptr(), salt, seed, observer_entity);
	}
	return hear_noises_and_apply(observer, noise_ids, noise_positions, noise_loudness, noise_numbers, noise_teams, noise_team_known, hearing,
			tick, salt, seed, observer_entity, continuous_ticks, observer_team);
}

Array AIMemoryWriter::apply_hearing_from_job(Object *job_object, const PackedInt64Array &noise_ids,
		const PackedVector3Array &noise_positions, const PackedFloat64Array &noise_loudness, const PackedInt64Array &noise_numbers,
		const PackedInt64Array &noise_teams, const PackedByteArray &noise_team_known, const PackedFloat64Array &hearing, int64_t notices,
		int64_t from_tick, int64_t tick, int64_t salt, int64_t seed, int64_t observer_entity, int64_t rate, int64_t continuous_ticks,
		int64_t observer_team) {
	Node3D *observer = Object::cast_to<Node3D>(ObjectDB::get_instance(_observer));
	if (hearing.size() < 4 || !collect_footsteps(Object::cast_to<AISensingJob>(job_object), notices, observer_team, from_tick, tick, rate,
				hearing.ptr(), salt, seed, observer_entity)) {
		return Array();
	}
	return hear_noises_and_apply(observer, noise_ids, noise_positions, noise_loudness, noise_numbers, noise_teams, noise_team_known, hearing,
			tick, salt, seed, observer_entity, continuous_ticks, observer_team);
}

// apply_hearing_from_job's footsteps: the job's candidates' into _stimuli (cleared first). False (nothing collected) without a job
// result for this pawn and tick.
bool AIMemoryWriter::collect_footsteps(AISensingJob *job, int64_t notices, int64_t observer_team, int64_t from_tick, int64_t tick,
		int64_t rate, const double *hearing, int64_t salt, int64_t seed, int64_t observer_entity) {
	Node3D *observer = Object::cast_to<Node3D>(ObjectDB::get_instance(_observer));
	if (job == nullptr || observer == nullptr || _table.is_null()) {
		return false;
	}
	int64_t count = 0;
	Vector3 eye;
	const AISensingJob::Candidate *candidates = job->take(observer, tick, count, eye, false); // sight's take counted the pass
	if (candidates == nullptr) {
		return false;
	}
	_stimuli.clear();
	_missed.clear();
	// The job's candidates in its order, freed ones left out: the list AISensingJob.get_candidates gives HearingSense.full_pass.
	for (int64_t c = 0; c < count; ++c) {
		Node3D *candidate = Object::cast_to<Node3D>(ObjectDB::get_instance(candidates[c].id));
		if (candidate == nullptr || candidate == observer) {
			continue;
		}
		// The entity number is the job's table key, the same as EntityNumber.of (apply_sight reads it the same way).
		hear_footsteps(observer, candidate, candidates[c].key, notices, observer_team, from_tick, tick, rate, hearing, salt, seed,
				observer_entity);
	}
	return true;
}

// entity: the candidate's entity number, or -1 to ask it (Pawn.entity_number) once it's known to be heard.
void AIMemoryWriter::hear_footsteps(Node3D *observer, Node3D *candidate, int64_t entity, int64_t notices, int64_t observer_team,
		int64_t from_tick, int64_t tick, int64_t rate, const double *hearing, int64_t salt, int64_t seed,
		int64_t observer_entity) {
	// AIStimulusSource's defaults, for a pawn without one.
	constexpr int64_t WALK_STEP_TICKS = 30, SPRINT_STEP_TICKS = 20;
	constexpr double WALK_LOUDNESS = 1.0, SPRINT_LOUDNESS = 1.5, MOVING_SPEED = 0.5, SPRINT_SPEED = 7.0;
	const int64_t team = int64_t(candidate->get(_names.team));
	const bool foe = notices == NOT_FRIENDLY ? hostility_cap(observer_team, team) > 0.0 : hostility_floor(observer_team, team) >= 1.0;
	if (!foe || is_dead(candidate, _names.dead)) {
		return;
	}
	Node *own = candidate->get_node_or_null(_names.source_path);
	if (own != nullptr && !bool(own->get(_names.heard))) {
		return; // AIStimulusSource.can_be_heard
	}
	// AIStimulusSource.footstep_between.
	if (own != nullptr && !bool(own->get(_names.footsteps))) {
		return;
	}
	CharacterBody3D *body = Object::cast_to<CharacterBody3D>(candidate);
	const Vector3 velocity = body ? body->get_velocity() : Vector3();
	const double speed = double(Vector2(velocity.x, velocity.z).length()); // a Vector2's 32-bit floats, as GDScript works it out
	const double moving = own ? double(own->get(_names.moving_speed)) : MOVING_SPEED;
	if (speed <= moving || tick <= from_tick) {
		return;
	}
	const bool sprinting = speed > (own ? double(own->get(_names.sprint_speed)) : SPRINT_SPEED);
	const int64_t step_ticks = sprinting ? (own ? int64_t(own->get(_names.sprint_step)) : SPRINT_STEP_TICKS)
										 : (own ? int64_t(own->get(_names.walk_step)) : WALK_STEP_TICKS);
	const double step_loudness = sprinting ? (own ? double(own->get(_names.sprint_loudness)) : SPRINT_LOUDNESS)
										   : (own ? double(own->get(_names.walk_loudness)) : WALK_LOUDNESS);
	const int64_t every = std::max<int64_t>(1, fade_math::at_rate(step_ticks, rate));
	if (entity < 0) {
		entity = int64_t(candidate->call(_names.entity_number));
	}
	// A step falls on each tick where (tick + entity number) is a multiple of every; one fell if the count changed across the window.
	// GDScript's ints wrap, and it divides them as floats.
	const double now_steps = std::floor(double(int64_t(uint64_t(tick) + uint64_t(entity))) / double(every));
	const double then_steps = std::floor(double(int64_t(uint64_t(from_tick) + uint64_t(entity))) / double(every));
	if (now_steps == then_steps) {
		return;
	}
	const double loudness = step_loudness * (own ? double(own->get(_names.loudness)) : 1.0);
	if (loudness > 0.0) {
		hear(observer, candidate, entity, true, team, candidate->get_global_position(), loudness, hearing, tick, salt, seed, observer_entity);
	}
}

Array AIMemoryWriter::hear_noises_and_apply(Node3D *observer, const PackedInt64Array &noise_ids, const PackedVector3Array &noise_positions,
		const PackedFloat64Array &noise_loudness, const PackedInt64Array &noise_numbers, const PackedInt64Array &noise_teams,
		const PackedByteArray &noise_team_known, const PackedFloat64Array &hearing, int64_t tick, int64_t salt, int64_t seed,
		int64_t observer_entity, int64_t continuous_ticks, int64_t observer_team) {
	// A noise's source may be any node, so its entity number and team (a pawn's only) come with it, worked out in GDScript as
	// HearingSense's own pass does (EntityNumber.of, AIStimulusBatch.add).
	const int64_t noises = std::min({ noise_ids.size(), noise_positions.size(), noise_loudness.size(), noise_numbers.size(), noise_teams.size(),
			noise_team_known.size() });
	for (int64_t n = 0; n < noises; ++n) {
		Object *source = ObjectDB::get_instance(uint64_t(noise_ids[n]));
		if (source == nullptr) {
			continue;
		}
		hear(observer, source, noise_numbers[n], noise_team_known[n] != 0, noise_teams[n], noise_positions[n], noise_loudness[n],
				hearing.ptr(), tick, salt, seed, observer_entity);
	}
	if (_stimuli.empty()) {
		return nothing_heard(); // HearingSense applies nothing when it heard nothing
	}
	return apply_stimuli(tick, continuous_ticks, observer_team, true);
}

void AIMemoryWriter::hear(Node3D *observer, Object *source, int64_t entity, bool has_team, int64_t team, const Vector3 &at, double loudness,
		const double *hearing, int64_t tick, int64_t salt, int64_t seed, int64_t observer_entity) {
	const double reach = hearing[0] * loudness;
	const double distance = double(observer->get_global_position().distance_to(at));
	if (reach <= 0.0 || distance > reach) {
		return;
	}
	const double strength = 1.0 - distance / reach;
	const double precision = hearing[3];
	Vector3 position = at;
	if (precision < 1.0) {
		// AISenseBase.blurred: up to half the distance times (1 - precision) away, flat, in a direction from the AI's random numbers.
		const int64_t blur_salt = salt ^ entity;
		const double away = (1.0 - clamp_unit(precision)) * distance * 0.5 * deterministic_random::unit(seed, observer_entity, tick, blur_salt);
		const double angle = deterministic_random::unit(seed, observer_entity, tick, blur_salt + 1) * 6.283185307179586; // GDScript's TAU
		position = at + Vector3(real_t(std::cos(angle) * away), 0.0f, real_t(std::sin(angle) * away));
	}
	Stimulus stimulus;
	stimulus.entity = entity;
	stimulus.instance_id = int64_t(source->get_instance_id());
	stimulus.awareness = float(hearing[1] * strength);
	stimulus.certainty = float(hearing[2] * strength);
	stimulus.position = position;
	stimulus.seen = false;
	stimulus.has_team = has_team;
	stimulus.team = has_team ? team : 0;
	_stimuli.push_back(stimulus);
}

// SightSense._clear_line: against the geometry when there is one and pawns can't block sight (they aren't in it), else a physics ray
// that mustn't stop at either end's own body.
bool AIMemoryWriter::clear_line(Node3D *observer, Node3D *target, const Vector3 &eye, const Vector3 &aim, uint32_t mask, Object *geometry,
		PhysicsDirectSpaceState3D *&space) {
	const uint32_t layers = layer_of(observer) | layer_of(target);
	SightGeometry *lines = Object::cast_to<SightGeometry>(geometry);
	if (lines != nullptr && (mask & layers) == 0) {
		return !lines->blocked(eye, aim, mask);
	}
	if (space == nullptr) {
		const Ref<World3D> world = observer->get_world_3d();
		if (world.is_null()) {
			return false; // out of a world: nothing to see through
		}
		space = world->get_direct_space_state();
	}
	_ray->set_from(eye);
	_ray->set_to(aim);
	_ray->set_collision_mask(mask);
	// Either may be a plain Node3D (no body): each body that the ray could hit is left out on its own, so the ray never stops on the
	// observer or the target themselves.
	TypedArray<RID> exclude;
	if (mask & layers) {
		if (CollisionObject3D *observer_body = Object::cast_to<CollisionObject3D>(observer)) {
			exclude.push_back(observer_body->get_rid());
		}
		if (CollisionObject3D *target_body = Object::cast_to<CollisionObject3D>(target)) {
			exclude.push_back(target_body->get_rid());
		}
	}
	_ray->set_exclude(exclude);
	return space != nullptr && space->intersect_ray(_ray).is_empty();
}

// AIMemory.apply's loop, on the stimuli and misses collected: [a new entry was made, the entities that became certain].
Array AIMemoryWriter::apply_stimuli(int64_t tick, int64_t continuous_ticks, int64_t observer_team, bool has_observer_team) {
	Array result;
	Array became_certain;
	bool added = false;
	apply_collected(tick, continuous_ticks, observer_team, has_observer_team, added, became_certain);
	result.push_back(added);
	result.push_back(became_certain);
	return result;
}

// AIMemory.apply's loop: added is set if a new entry was made, and each entity that became certain is appended to became_certain.
void AIMemoryWriter::apply_collected(int64_t tick, int64_t continuous_ticks, int64_t observer_team, bool has_observer_team, bool &added,
		Array &became_certain) {
	if (_table.is_null()) {
		return;
	}
	AIFactTable &table = **_table;
	_order.clear();
	for (size_t i = 0; i < _stimuli.size(); ++i) {
		_order.emplace_back(_stimuli[i].entity, i);
	}
	std::sort(_order.begin(), _order.end()); // by entity number, then place: the order a sense found them in never matters
	for (const auto &entry : _order) {
		const Stimulus &stimulus = _stimuli[entry.second];
		Object *node = stimulus.instance_id != 0 ? ObjectDB::get_instance(uint64_t(stimulus.instance_id)) : nullptr;
		int64_t row = table.row_of(stimulus.entity);
		if (row < 0) {
			row = table.add_row(stimulus.entity, node);
			added = true;
		}
		const bool was_certain = table.number_at(row, _certainty, tick) >= 1.0;
		table.write_number(row, _certainty, double(stimulus.certainty), tick); // first: awareness picks its fade by certainty
		const bool certain = table.number_at(row, _certainty, tick) >= 1.0;
		table.write_number(row, _awareness, certain ? 1.0 : double(stimulus.awareness), tick);
		// A rough position (heard, felt) never replaces a sighting's while it's in view.
		if (stimulus.seen || tick > table.ticks_at(row, _in_view)) {
			table.write_position(row, _last_known, stimulus.position);
		}
		if (stimulus.seen) {
			table.write_ticks(row, _last_seen, tick, tick);
			table.write_ticks(row, _last_checked, tick, tick);
			table.write_ticks(row, _in_view, tick + continuous_ticks, tick);
		}
		if (stimulus.hostility > 0.0f) {
			table.write_number(row, _hostility, double(stimulus.hostility), tick);
		}
		if (stimulus.has_team && has_observer_team) {
			table.write_number(row, _disposition_floor, hostility_floor(observer_team, stimulus.team), tick);
			table.write_number(row, _disposition_cap, hostility_cap(observer_team, stimulus.team), tick);
		}
		if (stimulus.label != StringName()) {
			const int64_t column = label_column(stimulus.label);
			if (column >= 0) {
				table.write_ticks(row, column, tick, tick);
			}
		}
		if (certain && !was_certain && Object::cast_to<Node3D>(node) != nullptr) {
			became_certain.push_back(node);
		}
	}
	for (int64_t entity : _missed) {
		const int64_t row = table.row_of(entity);
		if (row >= 0) {
			table.write_ticks(row, _last_checked, tick, tick);
			table.write_ticks(row, _in_view, -1, tick);
		}
	}
}

Array AIMemoryWriter::sense_batch(const Array &writers, const PackedInt32Array &row_op_ends, const PackedInt64Array &row_numbers,
		const PackedByteArray &row_forget, const PackedByteArray &op_kinds, const PackedByteArray &op_notices,
		const PackedInt32Array &op_settings_at, const PackedFloat64Array &settings, const PackedInt64Array &op_numbers,
		const PackedFloat64Array &op_reals, const Array &op_targets, Object *job_object, Object *geometry, const PackedInt64Array &noise_ticks,
		const PackedInt64Array &noise_ids, const PackedVector3Array &noise_positions, const PackedFloat64Array &noise_loudness,
		const PackedInt64Array &noise_numbers, const PackedInt64Array &noise_teams, int64_t tick, int64_t rate) {
	const int64_t rows = writers.size();
	const int64_t ops = op_kinds.size();
	PackedByteArray flags;
	flags.resize(rows);
	flags.fill(0);
	Array certain;
	Array result;
	result.push_back(flags);
	result.push_back(certain);
	// The columns go together: a short one is a broken batch, not one to read past. Every row is handed back then, so GDScript runs
	// each pawn's pass as before.
	if (row_op_ends.size() != rows || row_numbers.size() < rows * 4 || row_forget.size() < rows || op_notices.size() < ops ||
			op_settings_at.size() < ops || op_numbers.size() < ops * 2 || op_reals.size() < ops * 2 || op_targets.size() < ops) {
		flags.fill(ROW_HANDED_BACK);
		result[0] = flags;
		ERR_FAIL_V_MSG(result, "AIMemoryWriter.sense_batch: the batch's columns don't match its rows and operations.");
	}
	const int64_t noises = std::min({ noise_ticks.size(), noise_ids.size(), noise_positions.size(), noise_loudness.size(),
			noise_numbers.size(), noise_teams.size() });
	AISensingJob *job = Object::cast_to<AISensingJob>(job_object);
	Array row_certain; // reused
	int64_t op = 0;
	for (int64_t r = 0; r < rows; ++r) {
		const int64_t first = op;
		const int64_t end = std::clamp<int64_t>(row_op_ends[r], first, ops);
		op = end;
		Object *writer_object = writers[r];
		AIMemoryWriter *writer = Object::cast_to<AIMemoryWriter>(writer_object);
		Node3D *observer = writer ? Object::cast_to<Node3D>(ObjectDB::get_instance(writer->_observer)) : nullptr;
		if (first == end) {
			continue;
		}
		// Checked before any operation, so a row is either done whole here or handed back untouched: the per-pawn calls fall back to
		// GDScript in the same cases (no job result for a full pass; the observer gone; no C++ table).
		const bool full = op_kinds[first] != SIGHT_REFRESH;
		if (writer == nullptr || observer == nullptr || !observer->is_inside_tree() || writer->_table.is_null() ||
				(full && (job == nullptr || !job->has_result(observer, tick)))) {
			flags.set(r, ROW_HANDED_BACK);
			continue;
		}
		const int64_t seed = row_numbers[4 * r];
		const int64_t entity = row_numbers[4 * r + 1];
		const int64_t continuous = row_numbers[4 * r + 2];
		const int64_t team = row_numbers[4 * r + 3];
		bool added = false;
		row_certain.clear();
		for (int64_t o = first; o < end; ++o) {
			const int64_t notices = op_notices[o];
			const int64_t at = op_settings_at[o];
			bool collected = false;
			switch (op_kinds[o]) {
				case SIGHT_FULL: {
					sight_rules::Settings sight;
					collected = sight.read_at(settings, at) && writer->collect_sight(job, sight, notices, geometry, tick, team);
				} break;
				case HEARING_FULL: {
					if (at < 0 || settings.size() < at + 4) {
						break;
					}
					const double *hearing = settings.ptr() + at;
					const int64_t from_tick = op_numbers[2 * o];
					const int64_t salt = op_numbers[2 * o + 1];
					if (!writer->collect_footsteps(job, notices, team, from_tick, tick, rate, hearing, salt, seed, entity)) {
						break;
					}
					// HearingSense._hear_natively's noise checks, per listener: after its last pass, not its own, from a foe.
					const uint64_t own = observer->get_instance_id();
					for (int64_t n = 0; n < noises; ++n) {
						if (noise_ticks[n] <= from_tick || noise_ticks[n] > tick || uint64_t(noise_ids[n]) == own) {
							continue;
						}
						const int64_t source_team = noise_teams[n];
						const bool foe = notices == NOT_FRIENDLY ? hostility_cap(team, source_team) > 0.0 : hostility_floor(team, source_team) >= 1.0;
						Object *source = foe ? ObjectDB::get_instance(uint64_t(noise_ids[n])) : nullptr;
						if (source != nullptr) {
							writer->hear(observer, source, noise_numbers[n], true, source_team, noise_positions[n], noise_loudness[n], hearing, tick,
									salt, seed, entity);
						}
					}
					collected = !writer->_stimuli.empty(); // HearingSense applies nothing when it heard nothing
				} break;
				case SIGHT_REFRESH: {
					sight_rules::Settings sight;
					Object *target = op_targets[o];
					collected = sight.read_at(settings, at) &&
							writer->collect_refresh(Object::cast_to<Node3D>(target), op_numbers[2 * o],
									op_reals[2 * o], sight, notices, op_reals[2 * o + 1], geometry, tick, team);
				} break;
				default:
					ERR_PRINT("AIMemoryWriter.sense_batch: an unknown operation; skipped.");
					break;
			}
			if (collected) {
				writer->apply_collected(tick, continuous, team, true, added, row_certain);
			}
		}
		if (full && row_forget[r] != 0) {
			writer->_table->forget(tick);
		}
		if (added || !row_certain.is_empty()) {
			flags.set(r, ROW_WAKE);
		}
		for (int64_t i = 0; i < row_certain.size(); ++i) {
			certain.push_back(r);
			certain.push_back(row_certain[i]);
		}
	}
	result[0] = flags; // a Packed array is copied into a Variant: the filled one goes in now
	return result;
}

// AIMemory._label_column: <label>_at, a ticks column marking the tick, made the first time it's marked.
int64_t AIMemoryWriter::label_column(const StringName &label) {
	const StringName name = String(label) + "_at";
	const int64_t column = _table->column_index(name);
	return column >= 0 ? column : _table->add_column(_table->make_column(name, AIFactTable::TICKS, AIFactTable::MARK_TICK));
}

void AIMemoryWriter::_bind_methods() {
	ClassDB::bind_method(D_METHOD("setup", "table", "observer"), &AIMemoryWriter::setup);
	ClassDB::bind_method(D_METHOD("apply", "batch", "tick", "continuous_ticks", "observer_team", "has_team"), &AIMemoryWriter::apply);
	ClassDB::bind_method(D_METHOD("apply_sight", "job", "sight_settings", "notices", "geometry", "tick", "continuous_ticks", "observer_team"),
			&AIMemoryWriter::apply_sight);
	ClassDB::bind_method(D_METHOD("refresh_sight", "target", "entity", "eye_yaw", "sight_settings", "notices", "detectability", "geometry",
								 "tick", "continuous_ticks", "observer_team"),
			&AIMemoryWriter::refresh_sight);
	ClassDB::bind_method(D_METHOD("apply_hearing", "candidates", "noise_ids", "noise_positions", "noise_loudness", "noise_numbers",
			"noise_teams", "noise_team_known", "hearing", "notices",
			"from_tick", "tick", "salt", "seed", "observer_entity", "rate", "continuous_ticks", "observer_team"), &AIMemoryWriter::apply_hearing);
	ClassDB::bind_method(D_METHOD("apply_hearing_from_job", "job", "noise_ids", "noise_positions", "noise_loudness", "noise_numbers",
			"noise_teams", "noise_team_known", "hearing", "notices",
			"from_tick", "tick", "salt", "seed", "observer_entity", "rate", "continuous_ticks", "observer_team"),
			&AIMemoryWriter::apply_hearing_from_job);
	ClassDB::bind_static_method("AIMemoryWriter", D_METHOD("sense_batch", "writers", "row_op_ends", "row_numbers", "row_forget", "op_kinds",
										 "op_notices", "op_settings_at", "settings", "op_numbers", "op_reals", "op_targets", "job", "geometry",
										 "noise_ticks", "noise_ids", "noise_positions", "noise_loudness", "noise_numbers", "noise_teams", "tick",
										 "rate"),
			&AIMemoryWriter::sense_batch);
	ClassDB::bind_static_method("AIMemoryWriter", D_METHOD("set_team_attitudes", "teams", "floors", "caps"), &AIMemoryWriter::set_team_attitudes);
	ClassDB::bind_static_method("AIMemoryWriter", D_METHOD("hostility_floor", "team", "other_team"), &AIMemoryWriter::hostility_floor);
	ClassDB::bind_static_method("AIMemoryWriter", D_METHOD("hostility_cap", "team", "other_team"), &AIMemoryWriter::hostility_cap);
}
