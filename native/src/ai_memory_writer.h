// Written by Claude (claude-opus-5-5), 2026-11-29. History: native/CHANGELOG.md.
// AIMemoryWriter: writes what an AI's senses noticed into its memory's fact table (a C++ AIFactTable), in C++: a stimulus batch,
// sight's and hearing's whole full passes straight from the sensing job's results, or sight's refresh of the one current target
// (docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Stimuli"; step 8j).
//
// GDScript: AIMemory makes one when its table is the C++ one, and calls it instead of its own apply(), which is the twin: the same
// rules, in the same order, so a pawn remembers the same things either way (ai_perception_selftest and the determinism check compare
// them). SightSense and HearingSense hand it the sensing job for a full pass, so no GDScript runs per candidate and no candidate
// list is built, and SightSense the target for a refresh (SightSense._check_all is that one's twin; the senses' own passes over the
// job's candidates are the full passes' twins).
//
// The AI batcher (AIBatchRunner) runs many pawns' passes in one call, sense_batch, which loops over the same functions.
//
// The rules (AIMemory.apply): stimuli in entity-number order, then misses. A stimulus adds certainty, then awareness (full if the
// entry is now certain), moves the last known position (a rough one only once a sighting is out of view), and, seen, the last seen and
// checked ticks and the in-view deadline; it adds gained hostility, writes the team attitude table's floor and cap for the entity's
// team, and marks its label's <label>_at column. A miss marks the check and ends the in-view hold.
//
// The team attitude table is copied here (set_team_attitudes, from TeamRegistry), for the floors and caps and for sight's "is it a
// foe" check, so neither calls GDScript.
// REFACTOR: kept twice, here and in AIMemory.apply with SightSense's and HearingSense's passes (reusable, extensible); see the row in
// native/CHANGELOG.md.
#pragma once

#include "ai_sight_rules.h"

#include <godot_cpp/classes/physics_ray_query_parameters3d.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>
#include <vector>

namespace godot {

class AIFactTable;
class AISensingJob;
class Node3D;
class PhysicsDirectSpaceState3D;

class AIMemoryWriter : public RefCounted {
	GDCLASS(AIMemoryWriter, RefCounted)

public:
	AIMemoryWriter();

	// The table it writes (a C++ AIFactTable with memory's columns; their names are AIMemory's constants) and the pawn it remembers
	// for (its node, for sight's eyes and rays). False if the table isn't a C++ AIFactTable or a column is missing.
	bool setup(Object *table, Object *observer);

	// Applies an AIStimulusBatch. continuous_ticks: AIMemory.continuous_sighting_ticks at the match's rate. observer_team: the pawn's
	// team now (has_team false for a memory without a pawn: no floors or caps written). Returns [a new entry was made (bool), the
	// entities that became certain (nodes)].
	Array apply(Object *batch, int64_t tick, int64_t continuous_ticks, int64_t observer_team, bool has_team);

	// Sight's full pass from the sensing job's result for this pawn and tick: the same checks SightSense makes per candidate (alive,
	// in the tree, a foe by `notices`, can be seen), the ray where the job couldn't test it, then apply. sight_settings: SightSense's,
	// in the job's order; geometry: the shared SightGeometry, or null for physics rays. Returns what apply() returns, or an empty
	// Array if the job had no result for this pawn and tick (the pass then runs in GDScript).
	Array apply_sight(Object *job, const PackedFloat64Array &sight_settings, int64_t notices, Object *geometry, int64_t tick,
			int64_t continuous_ticks, int64_t observer_team);

	// Sight's refresh (SightSense.refresh): the same checks and rule as a full pass, for one target, without the sensing job: its
	// visibility from the observer's eyes facing eye_yaw, the target's detectability as given, the ray here. entity: the target's
	// entity number. Returns what apply() returns, or an empty Array if the observer or the table isn't there (the refresh then runs in
	// GDScript). SightSense._check_all is its GDScript twin.
	Array refresh_sight(Object *target, int64_t entity, double eye_yaw, const PackedFloat64Array &sight_settings, int64_t notices,
			double detectability, Object *geometry, int64_t tick, int64_t continuous_ticks, int64_t observer_team);

	// Hearing's full pass (HearingSense.full_pass): each candidate pawn's footsteps since from_tick, on its schedule, then each noise
	// (already checked in GDScript: a foe that can be heard), heard within hearing_range × loudness, gains scaled by nearness, the
	// position blurred by precision with the AI's deterministic random numbers. hearing: [hearing_range, awareness_gain, certainty_gain,
	// precision]. seed and observer_entity: AIManager.effective_seed() and the pawn's entity number, for the random numbers; salt: the
	// sense's. rate: the match's tick rate, for the step schedules. Returns what apply() returns ([false, []] if it heard nothing).
	Array apply_hearing(const Array &candidates, const PackedInt64Array &noise_ids, const PackedVector3Array &noise_positions,
			const PackedFloat64Array &noise_loudness, const PackedInt64Array &noise_numbers, const PackedInt64Array &noise_teams,
			const PackedByteArray &noise_team_known, const PackedFloat64Array &hearing, int64_t notices, int64_t from_tick, int64_t tick,
			int64_t salt, int64_t seed, int64_t observer_entity, int64_t rate, int64_t continuous_ticks, int64_t observer_team);

	// The same pass with its candidates straight from the sensing job's result for this pawn and tick (what
	// AISensingJob.get_candidates would list, with each one's entity number), so no candidate list is built in GDScript and no entity
	// number asked of it. Returns an empty Array if the job has no result for this pawn and tick (the pass then runs as apply_hearing).
	Array apply_hearing_from_job(Object *job, const PackedInt64Array &noise_ids, const PackedVector3Array &noise_positions,
			const PackedFloat64Array &noise_loudness, const PackedInt64Array &noise_numbers, const PackedInt64Array &noise_teams,
			const PackedByteArray &noise_team_known, const PackedFloat64Array &hearing, int64_t notices, int64_t from_tick, int64_t tick,
			int64_t salt, int64_t seed, int64_t observer_entity, int64_t rate, int64_t continuous_ticks, int64_t observer_team);

	// The AI batcher's sense phase (AIBatchRunner; docs/pawn/AI_BATCHER_PROPOSAL.md, round 2): many pawns' full passes and refreshes
	// in one call, each pawn's row done as its own calls would do it, in the same order (the loop calls the same row functions:
	// apply_sight's, apply_hearing_from_job's and refresh_sight's searches, then apply's loop), so a pawn remembers the same things
	// with the batch on or off. Rows are pawns (writers: each one's AIMemoryWriter), in the runner's order; each row's operations
	// (its senses, in tree order) are op_kinds[row_op_ends[row - 1] .. row_op_ends[row]], one of SenseOp:
	//   SIGHT_FULL     apply_sight with the 11 settings at op_settings_at (SightSense's, as for the job)
	//   HEARING_FULL   apply_hearing_from_job with the 4 settings at op_settings_at; op_numbers: [from tick, salt]; the noises are
	//                  every pawn's this tick (gathered once in GDScript: sources that are live pawns and can be heard), each heard by
	//                  a row if it falls after its from tick, isn't its own, and comes from a foe by its notices
	//   SIGHT_REFRESH  refresh_sight with the 11 settings at op_settings_at, the target op_targets[op], op_numbers [target's entity
	//                  number, -], op_reals [eye yaw, the target's detectability]
	// op_notices: each sense's AISenseBase.Notices. row_numbers, 4 a row: [AIManager.effective_seed(), the pawn's entity number,
	// continuous_sighting_ticks at the match's rate, its team]. row_forget: 1 to forget faded entries after a full pass (AIFactTable
	// forget, as AIMemory.forget_old does when nobody listens to entity_forgotten). A full row whose pawn has no job result for this
	// tick, or isn't in the tree, is handed back untouched (GDScript runs its pass as before); so is a refresh row whose pawn isn't.
	// Returns [PackedByteArray of SenseRowFlags a row, Array of (row, node) pairs, flat: the entities that became certain, in order].
	static Array sense_batch(const Array &writers, const PackedInt32Array &row_op_ends, const PackedInt64Array &row_numbers,
			const PackedByteArray &row_forget, const PackedByteArray &op_kinds, const PackedByteArray &op_notices,
			const PackedInt32Array &op_settings_at, const PackedFloat64Array &settings, const PackedInt64Array &op_numbers,
			const PackedFloat64Array &op_reals, const Array &op_targets, Object *job, Object *geometry, const PackedInt64Array &noise_ticks,
			const PackedInt64Array &noise_ids, const PackedVector3Array &noise_positions, const PackedFloat64Array &noise_loudness,
			const PackedInt64Array &noise_numbers, const PackedInt64Array &noise_teams, int64_t tick, int64_t rate);
	enum SenseOp { SIGHT_FULL = 0, HEARING_FULL = 1, SIGHT_REFRESH = 2 };
	enum SenseRowFlags { ROW_WAKE = 1, ROW_HANDED_BACK = 2 }; // wake: a new entry or one became certain (AIMemory._after_apply)

	// The team attitude table (TeamRegistry): for each listed pair (teams[2i] toward teams[2i+1]) its hostility floor and cap; pairs not
	// listed get the defaults, 0 and 0 within a team, 1 and 1 between teams.
	static void set_team_attitudes(const PackedInt64Array &teams, const PackedFloat64Array &floors, const PackedFloat64Array &caps);
	static double hostility_floor(int64_t team, int64_t other_team);
	static double hostility_cap(int64_t team, int64_t other_team);

	// AISenseBase.Notices.
	enum Notices { HOSTILE = 0, NOT_FRIENDLY = 1 };

protected:
	static void _bind_methods();

private:
	// The names it reads by, built with the writer. Not function-local statics: those are destroyed as the library unloads, after
	// Godot has torn down its StringName pool (a crash or a leak at exit; ai_decider.h says the same).
	struct Names {
		StringName dead{"dead"}, team{"team"}, entity_number{"entity_number"}, seen{"seen"}, heard{"heard"}, footsteps{"footsteps"};
		StringName moving_speed{"moving_speed"}, sprint_speed{"sprint_speed"}, sprint_step{"sprint_step_ticks"};
		StringName sprint_loudness{"sprint_loudness"}, walk_step{"walk_step_ticks"}, walk_loudness{"walk_loudness"}, loudness{"loudness"};
		NodePath source_path{"AIStimulusSource"};
	};
	Names _names;

	struct Stimulus {
		int64_t entity = 0;
		int64_t instance_id = 0;
		float awareness = 0.0f; // float, as the batch's PackedFloat32Array holds it, so both twins add the same numbers
		float certainty = 0.0f;
		Vector3 position;
		bool seen = false;
		float hostility = 0.0f;
		StringName label;
		bool has_team = false;
		int64_t team = 0;
	};

	Array apply_stimuli(int64_t tick, int64_t continuous_ticks, int64_t observer_team, bool has_observer_team);
	void apply_collected(int64_t tick, int64_t continuous_ticks, int64_t observer_team, bool has_observer_team, bool &added,
			Array &became_certain);
	// The searches, each filling _stimuli and _missed (cleared first) for apply_collected; split from the calls above so sense_batch
	// runs the same ones.
	bool collect_sight(AISensingJob *job, const sight_rules::Settings &sight, int64_t notices, Object *geometry, int64_t tick,
			int64_t observer_team);
	bool collect_refresh(Node3D *target, int64_t entity, double eye_yaw, const sight_rules::Settings &sight, int64_t notices,
			double detectability, Object *geometry, int64_t tick, int64_t observer_team);
	bool collect_footsteps(AISensingJob *job, int64_t notices, int64_t observer_team, int64_t from_tick, int64_t tick, int64_t rate,
			const double *hearing, int64_t salt, int64_t seed, int64_t observer_entity);
	bool may_see(Node3D *observer, Node3D *target, int64_t notices, int64_t observer_team, int64_t &team);
	void sense_one(Node3D *observer, Node3D *target, int64_t entity, int64_t team, const sight_rules::Settings &sight, const Vector3 &eye,
			const Vector3 &aim, const Vector3 &position, double visibility, int64_t ray, Object *geometry, PhysicsDirectSpaceState3D *&space,
			int64_t tick);
	int64_t label_column(const StringName &label);
	// HearingSense.full_pass for one candidate pawn (entity: its entity number): its footsteps since from_tick, heard if they reach.
	void hear_footsteps(Node3D *observer, Node3D *candidate, int64_t entity, int64_t notices, int64_t observer_team, int64_t from_tick,
			int64_t tick, int64_t rate, const double *hearing, int64_t salt, int64_t seed, int64_t observer_entity);
	// HearingSense's noises (already checked in GDScript), then apply: the end of both hearing passes.
	Array hear_noises_and_apply(Node3D *observer, const PackedInt64Array &noise_ids, const PackedVector3Array &noise_positions,
			const PackedFloat64Array &noise_loudness, const PackedInt64Array &noise_numbers, const PackedInt64Array &noise_teams,
			const PackedByteArray &noise_team_known, const PackedFloat64Array &hearing, int64_t tick, int64_t salt, int64_t seed,
			int64_t observer_entity, int64_t continuous_ticks, int64_t observer_team);
	// HearingSense._hear: one sound at `at`, from this source, into _stimuli if it reaches.
	void hear(Node3D *observer, Object *source, int64_t entity, bool has_team, int64_t team, const Vector3 &at, double loudness, const double *hearing,
			int64_t tick, int64_t salt, int64_t seed, int64_t observer_entity);
	bool clear_line(Node3D *observer, Node3D *target, const Vector3 &eye, const Vector3 &aim, uint32_t mask, Object *geometry,
			PhysicsDirectSpaceState3D *&space);

	Ref<AIFactTable> _table;
	uint64_t _observer = 0;
	int64_t _awareness = -1, _certainty = -1, _last_known = -1, _last_seen = -1, _last_checked = -1, _in_view = -1;
	int64_t _hostility = -1, _disposition_floor = -1, _disposition_cap = -1;
	std::vector<Stimulus> _stimuli; // reused
	std::vector<int64_t> _missed; // entity numbers, reused
	std::vector<std::pair<int64_t, size_t>> _order; // reused
	Ref<PhysicsRayQueryParameters3D> _ray;
};

} // namespace godot
