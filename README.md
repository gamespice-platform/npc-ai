[![NPC AI - GameSpice addon](https://raw.githubusercontent.com/gamespice-platform/npc-ai/main/docs/banner.png)](https://moddingcommunity.com/a/56-gs-npc-ai)

How NPCs make decisions in a Godot 4.7+ game. It is the decision half of [GameSpice NPC](https://github.com/gamespice-platform/npc): you describe what an NPC does with a behaviour tree, a state machine, or a score-based (utility) chooser, and gs-npc-ai runs it. It also gives each NPC a character (so two NPCs on one tree behave differently), squad tactics, hearing, cover, shooting, and steering for crowds. Part of TMC's open source [**GameSpice**](https://gamespice.net) collection (MIT licence).

> gs-npc-ai is a [GameSpice](https://gamespice.net) addon, MIT licensed and built with Claude Code. Its headless suite starts at `examples/npc_ai_selftest.tscn`. The games in [Zee's Games](https://zeesgames.com) are built on the GameSpice addons and run on live servers, and the games with computer-controlled players run their decisions on it.

## In game

A horde in [Zombie Zone](https://github.com/zees-games/game-zombie-zone), whose NPC decisions run on this addon.

![A zombie horde in Zombie Zone](https://raw.githubusercontent.com/zees-games/game-zombie-zone/main/docs/screenshots/horde.png)

## Install / Getting started

Copy `addons/gs_npc_ai/`, `addons/gs_npc/` and [GameSpice Core](https://github.com/gamespice-platform/core)'s `addons/gs_core/` into your project and enable them under **Project > Project Settings > Plugins**. Only the brain class touches gs-npc.

```bash
git clone https://github.com/gamespice-platform/npc-ai
cp -r npc-ai/addons/gs_npc_ai your-project/addons/   # then enable the plugin; copy gs_core too
```

## What it does

| Piece | What it does | More | State |
| --- | --- | --- | --- |
| Behaviour tree (`GSNpcAiSelector`, `GSNpcAiSequence`, `GSNpcAiLeaf`, `GSNpcAiNativeLeaf`, decorators, `GSNpcAiParallel`) | Picks what to do each tick and remembers what was running. | [docs/decisions.md](docs/decisions.md) | Works |
| State machine (`GSNpcAiMachine`, `GSNpcAiState`) | For NPCs that are simpler than a tree. | [docs/decisions.md](docs/decisions.md) | Works |
| Blackboard (`GSNpcAiBlackboard`) | Per-NPC memory whose entries expire. | [docs/decisions.md](docs/decisions.md) | Works |
| Utility scoring (`GSNpcAiUtility`, `GSNpcAiCurve`, `GSNpcAiPersonality`) | Scores actions with response curves and picks one without flip-flopping. | [docs/utility.md](docs/utility.md) | Works |
| Character and skill (`GSNpcAiCharacter`, `GSNpcAiSkill`) | Per-NPC reaction time, aim, memory, aggression. Server-wide difficulty. | [docs/character.md](docs/character.md) | Works |
| Tactics (`GSNpcAiSquads`, `GSNpcAiSounds`, `GSNpcAiMemory`, `GSNpcAiHeatmap`) | Squads, hearing, cover, shooting, learned player routes. | [docs/tactics.md](docs/tactics.md) | Works |
| Steering and avoidance (`GSNpcAiSteering`, `GSNpcAiAvoidance`, `GSNpcAiCrowd`) | Spacing and local avoidance for crowds. Opt in. | [docs/avoidance.md](docs/avoidance.md) | Works |
| Scheduler (`GSNpcAiScheduler`) | Thinks less often for NPCs far from players. Opt in. | [docs/scheduler.md](docs/scheduler.md) | Works |
| Map annotation (`GSNpcAiNavAnnotator`) | Finds jump and drop links, cover, hiding spots and chokepoints from a baked navigation mesh. | [docs/navigation-annotations.md](docs/navigation-annotations.md) | Works |

## Quick start

```gdscript
extends "res://addons/gs_npc_ai/runtime/gs_npc_ai_brain.gd"

func _build() -> void:
    initial_state = &"idle"

    machine = GSNpcAiMachine.new()
    machine.add(GSNpcAiState.make(&"idle")
        .when(func(_c): return npc.has_target(), &"chasing"))
    machine.add(GSNpcAiState.make(&"chasing")
        .when(func(_c): return not npc.has_target(), &"searching"))
    machine.add(GSNpcAiState.make(&"searching")
        .when(func(_c): return npc.has_target(), &"chasing")
        .after(3.0, &"idle"))

    tree = GSNpcAiSelector.new(&"root", [
        GSNpcAiSequence.reactive_with(&"chase", [
            GSNpcAiLeaf.Condition.new(&"has a target", func(_c): return npc.has_target()),
            GSNpcAiLeaf.Action.new(&"walk at it", _chase),
        ]),
        GSNpcAiLeaf.Action.new(&"wander", _wander),
    ])

func _chase(ctx: GSNpcAiContext) -> int:
    ctx.put(&"last_seen", target_position(), 6.0)      # remembered for six seconds
    steer_with_spacing(target_position(), 4.0, ctx.delta)
    return GSNpcAiNode.Status.RUNNING
```

## Two rules to know

1. **A node that returned RUNNING is resumed next tick, not restarted.** The composites keep the resume position and `tick()` cannot be overridden, so you cannot get this wrong by accident.
2. **A check followed by an action that never finishes needs a reactive sequence.** Use `GSNpcAiSequence.reactive_with()` so the check is asked again every tick. A plain sequence is for steps done in order.

## Characters and difficulty

A tree decides what an NPC does. A `GSNpcAiCharacter` decides how well. It sets reaction time, alertness, memory, aim accuracy and skill, turn rate, aggression, self-preservation, vengefulness, camping and tactics. Presets: `easy()`, `normal()`, `hard()`, `nightmare()`.

```gdscript
brain.character = GSNpcAiCharacter.hard().with_seed(npc.instance_id)

# In the "shoot at it" branch:
if not ctx.has_reacted(npc.target_since):   # use target_since, not engaged_at
    return GSNpcAiNode.Status.RUNNING       # seen it, not acted on it yet
var at := ctx.character.aim_point(muzzle, target.position, target.velocity, 900.0, shot)
```

A catalogue can name a preset in a definition's `meta`, for example `"skill": "hard"`. All randomness is a hash of the character's seed and a number you pass, so the same shot always misses the same way and a replay matches the server. Give each NPC its own seed.

### Server difficulty

`GSNpcAiSkill` lets a server operator make every NPC smarter or slower without editing catalogues. It moves each character toward the easy or nightmare preset instead of replacing it, and live NPCs pick the change up on their next tick. Personality is never changed.

| Cvar | Default | What it does |
| --- | --- | --- |
| `npc_skill` | `0` | `easy`, `normal`, `hard`, `nightmare`, or a number from -1 to 1 (values outside are clamped). 0 is as authored. |
| `npc_reaction_scale` | `1` | Multiplies every reaction time. 0.5 reacts twice as fast. |
| `npc_reaction_min` | `0.05` | Lowest reaction time in seconds. 0 allows instant reactions. NPCs authored with no reaction time are left alone. |

```gdscript
game.npc_skill.bind_cvars(add_cvar, GSConVar.FLAG_NOTIFY)   # in a gs-server module, once
game.npc_skill.attach(spawner)                               # before the first spawn
```

GameSpice Server is not required: `bind_cvars` accepts any function shaped like `add_cvar`.

## Tactics

Attach a `GSNpcAiSquads` and a `GSNpcAiSounds` to the spawner and name a squad in a definition's `meta`. Every `GSNpcAiBrain` then, with no game code:

- turns what it senses into conditions (`SEE_ENEMY`, `NEW_ENEMY`, `LOST_ENEMY`, `LOW_HEALTH`, `HEAR_COMBAT`, `HAS_ATTACK_SLOT` and others) that guards and interrupts can read;
- remembers several enemies: where, how it knows, how fast they moved, who hurt it;
- hears gunfire, footsteps and danger, scaled by its alertness;
- calls out what it sees so squadmates come to help;
- turns no faster than its character allows.

Ready-made leaves for your tree: `flee_danger`, `surround`, `search`, `find_cover` and `take_cover`, `ready_to_fire`, `aim_solution`, `hold_range`, `claim_role` and `patrol_hot`. Only a squad's attackers go at the target; the others ring it. `GSNpcAiHeatmap` learns where players go and `GSNpcAiHeatKeeper` saves one per map. Details and a full tree example are in [docs/tactics.md](docs/tactics.md).

## Try it

```bash
godot --headless --path . --import
timeout 180 godot --headless --path . res://examples/npc_ai_selftest.tscn
```

The suite exits non-zero on failure. Other suites live in `examples/`. `tools/trace_surround.gd` and `tools/plot_trace.py` draw a squad's movement from above; `tools/annotate_map.gd` runs the map annotator on a map.

## Documentation

- [`docs/history.md`](docs/history.md): History.
- [`docs/avoidance.md`](docs/avoidance.md): The opt-in local avoidance: RVO through the navigation server or an own velocity-obstacle pass, the capability probe, tier-aware cost, what was...
- [`docs/character.md`](docs/character.md): GSNpcAiCharacter, the reaction clock, reproducible randomness and per-NPC seeds, GSNpcAiSkill and its cvars, alertness and memory, search() and...
- [`docs/decisions.md`](docs/decisions.md): Why a separate addon, the RUNNING rule and abort(), reactive selectors and sequences, the state machine, the decorators, the blackboard, steering,...
- [`docs/navigation-annotations.md`](docs/navigation-annotations.md): What a map means to a body walking it, found from any map: drop, jump-up and gap links, hiding spots and cover, chokepoints, which floors count,...
- [`docs/scheduler.md`](docs/scheduler.md): The opt-in level-of-detail scheduler: tiers, budget, staggered phases, cached line-of-sight and path queries, measured cost.
- [`docs/tactics.md`](docs/tactics.md): Conditions, memory, sounds, squads, cover and turning; shooting gates and aim; roles; the heatmap and its keeper.
- [`docs/utility.md`](docs/utility.md): An opt-in layer that scores candidate actions from response curves and picks one, beside the tree and machine rather than replacing them.

## Used by

### Zee's Games

Zee's Games is a collection of games I made on GameSpice, for demonstration and for fun. They show what the platform can do, and they run on live servers you can join. Anybody can create games on GameSpice, and each addon is its own repository and can be used separately from the games and from the rest of GameSpice.

These games vendor it:

- [Fatal Contact](https://zeesgames.com/fatal-contact)
- [Airdrift](https://zeesgames.com/airdrift)
- [Playlot](https://zeesgames.com/playlot)
- [Hungario](https://zeesgames.com/hungario)
- [Zombie Zone](https://zeesgames.com/zombie-zone)
- [Hide n Seek](https://zeesgames.com/hide-n-seek)
- [Prop Hunt](https://zeesgames.com/prop-hunt)
- [Murder Mystery](https://zeesgames.com/murder-mystery)

The whole collection is at [zeesgames.com](https://zeesgames.com).

## Status

GameSpice is still a big work in progress and in active development. A lot of it works, but it is not ready yet.

GameSpice and the games built on it are now over 1.5 million lines of code as a whole. There is a lot to it, and that is a big part of why things take time. It is developed by one person right now, [gamemann](https://github.com/gamemann).

Expect rough edges and breaking changes. No dates are promised. Report problems on the [issue tracker](https://github.com/gamespice-platform/npc-ai/issues).

## Licence

MIT. See [LICENSE](LICENSE).
