extends RefCounted

## GameSpice NPC AI's API level. The rule for bumping it is on [GSAddonApi].
## LEVEL rises by one for anything new a game could call; OLDEST is raised to LEVEL when something callable is removed or changes meaning, since older packs no longer compile.

# 1: before this file existed. 2: map annotations (GSNpcAiNavAnnotations, GSNpcAiNavAnnotator, GSNpcAiNavDebug). 3: GSNpcAiTokenConfig, attack tokens on GSNpcAiSquad, GSNpcAiTactics.best_flank,
# GSNpcAiBrain.hold_off, line_clear and cruise_between_thinks, GSNpcAiScheduler. 4: utility scoring (GSNpcAiCurve, Personality, Utility, UtilityConfig, UtilityGate; GSNpcAiBrain.use_utility, utility_choose).
# 5: GSNpcAiCrowdGrid (per-tick spatial hash), GSNpcAiBrain.separation to override.

# 6: GSNpcAiAvoidance native separation pass (gs-sim GSSimNpcAiAvoid): native_enabled, is_native, static native_avoid.
# 7: GSNpcAiCrowd (per-director tick crowd, GSSimCrowdGrid), used by GSNpcAiBrain.separation.
# 8: GSNpcAiCrowd.spaced_direction (one native call for GSNpcAiBrain._spaced_direction), GSNpcAiBrain.strafe_period.

# 9: GSNpcAiTreeWalker (GSNpcAiBrain.tree walked by gs-sim GSSimNpcAiTree; no script version).
# 10: GSNpcAiScheduler.native, its walk over the brains in gs-sim GSSimNpcAiSched.
# 11: GSNpcAiTactics.ring_place (GSNpcAiBrain.surround's place in the ring, gs-sim GSSimNpcAiRing).

# 12: GSNpcAiSquads.prune and GSNpcAiHeatKeeper.tick run in gs-sim (needs its API 390).
# 13: GSNpcAiCrowd fills and asks its grid in gs-sim, and GSNpcAiContext.advance runs there (needs its API 417).
const LEVEL := 13
const OLDEST := 1
