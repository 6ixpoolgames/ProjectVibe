// Written by Claude (claude-opus-5-5), 2026-11-03. History: native/CHANGELOG.md.
// The navcore library's GDExtension entry point (bin/navcore.gdextension names navcore_library_init). It registers every class
// GDScript can make, and the NavServer engine singleton. native/README.md lists the classes and which scripts use them.
#include "ai_fact_table.h" // facts about entities in C++, the table behind AI memory (memory proposal, step 8j)
#include "ai_memory_writer.h" // writes what senses noticed into memory's fact table (memory proposal, step 8j)
#include "ai_pawn_grid.h" // who's near whom, for sensing and swing hits
#include "nav_hooks.h"
#include "nav_server.h"
#include "net_codec.h" // snapshot encoding in C++, NetworkSession's fast path
#include "net_snapshot_builder.h" // each client's snapshot packets in one call
#include "state_store.h" // the central record of every entity's state, tick by tick
#include "entity_table.h" // the shared table of plain entity data, pawn spec 16.9 (was PawnTable)
#include "job_scheduler.h" // worker threads for plain-data jobs, scaling spec step 2
#include "ai_sensing_job.h" // sensing's search on the workers, step 2
#include "sight_geometry.h" // line of sight in C++, step 4
#include "replay_motion_packer.h" // the replay's motion packing in C++
#include "replay_input_packer.h" // the replay's input channel in C++
#include "crowd_batch.h" // the crowd mover's batch in C++
#include "ai_decider.h" // AI behaviour decisions in C++, scaling spec 6.2
#include "visual_placement.h" // every pawn's Visual placed between ticks, in one call a frame
#include "remote_follower.h" // a client's snapshot-drawn entities placed in one call a tick
#include "client_snapshot_decoder.h" // a client's baselines and delta rebuilds in C++
#include "vfx/vfx_strips.h" // the effects runtime's beam strips and jagged lines
#include "vfx/vfx_curves.h" // the effects runtime's layer values over their life, placing layers and lights

#include <gdextension_interface.h>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

static NavServer *g_nav_server = nullptr;

static void initialize_navcore(ModuleInitializationLevel level) {
	if (level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	GDREGISTER_CLASS(NavHooks);
	GDREGISTER_CLASS(NavServer);
	GDREGISTER_CLASS(NetCodec);
	GDREGISTER_CLASS(NetSnapshotBuilder);
	GDREGISTER_CLASS(AIFactTable);
	GDREGISTER_CLASS(EntityTable); // before AIPawnGrid, which uses it
	GDREGISTER_CLASS(AIPawnGrid);
	GDREGISTER_CLASS(SightGeometry); // before the job and the store, which use it
	GDREGISTER_CLASS(JobScheduler);
	GDREGISTER_CLASS(AISensingJob); // after the grid and the scheduler it uses
	GDREGISTER_CLASS(AIMemoryWriter);
	GDREGISTER_CLASS(StateStore);
	GDREGISTER_CLASS(ReplayMotionPacker);
	GDREGISTER_CLASS(ReplayInputPacker);
	GDREGISTER_CLASS(CrowdBatch); // after the scheduler and the geometry it uses
	GDREGISTER_CLASS(AIDecider);
	GDREGISTER_CLASS(VisualPlacement);
	GDREGISTER_CLASS(RemoteFollower);
	GDREGISTER_CLASS(ClientSnapshotDecoder);
	GDREGISTER_CLASS(VfxStrips);
	GDREGISTER_CLASS(VfxCurves);
	g_nav_server = memnew(NavServer);
	Engine::get_singleton()->register_singleton("NavServer", g_nav_server);
}

static void uninitialize_navcore(ModuleInitializationLevel level) {
	if (level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	Engine::get_singleton()->unregister_singleton("NavServer");
	memdelete(g_nav_server);
	AIDecider::free_shared(); // the brains every decider shares
	g_nav_server = nullptr;
}

extern "C" {
GDExtensionBool GDE_EXPORT navcore_library_init(GDExtensionInterfaceGetProcAddress get_proc_address,
		const GDExtensionClassLibraryPtr library, GDExtensionInitialization *initialization) {
	GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
	init.register_initializer(initialize_navcore);
	init.register_terminator(uninitialize_navcore);
	init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init.init();
}
}
