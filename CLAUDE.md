# Wipeout Party — MultiplayerRaid

## Project Overview
2D pixel-art cooperative multiplayer dungeon crawler. 1–4 players select races, classes, progress through dungeons levels, fight enemies and bosses using 4 class-specific skills with cooldowns and equipping items which they receive from looting enemies or lootboxes gaines from bosses or achievements. Built in Godot 4.6 (ENet networking).

## Target Features
- 1–4 player co-op (ENet multiplayer)
- Procedurally generated dungeons with enemies and bosses, descending via stairs
- Multiple playable races and classes, each with 4 (unique) skills
- Skill cooldowns, boss health bars
- Stat progression and level system (planned)
- Loot boxes from bosses / achievements (planned)
- Player health bar (top-left) + ally bars (side, WIP)
- Skill bar at bottom of screen

## Architecture

### Autoloads
| Name | File | Purpose |
|------|------|---------|
| `Lobby` | `Scenes/UI/Menus/lobby.gd` | ENet server/client creation, PORT=7000, MAX_CONNECTIONS=3 |
| `PlayerManager` | `Scripts/Autoloads/PlayerManager.gd` | Centralized player data (id, class, health, position), `local_player_class`; signals: player_added, player_removed, player_health_changed |
| `Globals` | `Scripts/Autoloads/Globals.gd` | `isSingleplayer`, `isDebug` flags set by the main menu (debug auto-selects Mage) |
| `EventBus` | `Scripts/Autoloads/EventBus.gd` | Global signals: `player_earned_achievement` (commentator), `spawn_loot_box`, `safe_room_status_changed` |

Non-autoload globals: `Constants` (`Scripts/Utils/contants.gd` — scene/skin/icon/spell resource paths), `HelperFunctions` (`Scripts/Utils/helper_functions.gd` — `ClientInterpolate()`), `ClassData` (`Scripts/Autoloads/ClassData.gd`, a Resource despite the folder).

### Key Scripts
| Script | Extends | Role |
|--------|---------|------|
| `Scenes/Actors/player/player.gd` | CharacterBody2D | Movement, spell casting (`cast_spell` → `rpc_cast_spell`), health, camera, multiplayer authority |
| `Scripts/Autoloads/ClassData.gd` | Resource | Class definitions (stats, skin, icon, color, spells); `get_class_by_type()` |
| `Resources/Data/SpellData.gd` | Resource | Spell = targeting + delivery + shape + effects + cosmetics components |
| `Resources/Data/MonsterData.gd` | Resource | Reusable enemy/boss stat block scaled by `level` |
| `Resources/Data/BossAttackData.gd` | Resource | Boss attack: spell + `pattern` (single, combo, ring, volley, charge, hazard, summon), telegraph, cooldown, weight, `min_level` / `min_phase` unlock, `trigger_at_health` |
| `Resources/Data/BossDefinition.gd` | Resource | One boss: name, MonsterData, attacks, sprite sheet + frame ranges, body/hurtbox size, `keep_distance` (ranged), phase 2 threshold/speed/cooldown/tint, bar color |
| `Resources/Data/AchievementData.gd` / `ItemData.gd` | Resource | Achievement / item definitions |
| `Scenes/UI/Menus/menu/main_menu.gd` | Control | Singleplayer / Debug / Multiplayer entry |
| `Scenes/UI/Menus/menu/menu.gd` | Node | Lobby: class selection, player list, kick, `start_game` RPC, `change_level()` on `level_complete` |
| `Scenes/World/level.gd` | Node2D | Server spawns all players via PlayerSpawner; `level_complete` signal |
| `Scenes/World/level_01/player_spawner.gd` | MultiplayerSpawner | Spawns class scene from PlayerManager; round-robin `spawn_points` |
| `Scenes/World/dungeon_generator.gd` | Node2D | Procedural dungeon (see below) |
| `Scenes/World/Rooms/room.gd` | Node2D (`Room`) | Room base: `open_side()` carves a doorway, spawn point getters |
| `Scenes/World/Rooms/stairs_exit.gd` | Area2D | Exit stairs: activates when ≥ n-1 players stand in it (server) |
| `Scenes/Actors/enemies/regular/enemy.gd` | CharacterBody2D (`Enemy`) | Chase AI, `try_attack()` casts `monster_data.spells[0]` in range + line of sight (melee and ranged), faces its target, take_damage, die |
| `Scenes/Actors/enemies/ranged/ranged_caster.gd` | Enemy | Keeps distance, casts `monster_data.spells[0]` |
| `Scenes/Actors/enemies/boss/boss.gd` | CharacterBody2D (`Boss`) | Shared boss body configured by `definition`: dormant → chase → telegraph → attack (→ charge) → recover; enrage phase, health-triggered summons, stays in `arena_rect`, drops loot box |
| `Scenes/Actors/enemies/boss/boss_hazard.gd` | Node2D (`BossHazard`) | Telegraphed impacts resolving on their own (rockfall, meteors) / summoning circles |
| `Scenes/World/Dungeon/boss_arena.gd` | Node2D (`BossArena`) | Boss room: safe zone + rune line, seals all doors (barred, Environment layer) when a standing player crosses the line or hits the boss, reopens if everyone inside is downed or the boss dies; shows `BossHealthUI` (`Scenes/UI/BossBar/`) |
| `Scenes/Attacks/projectile.gd` / `spell_area.gd` | Area2D | Runtime nodes created by spell deliveries |
| `Scenes/UI/SpellBar/spell_bar.gd` / `spell_button.gd` | HBoxContainer / Button | Spell buttons, hotkeys (spell_1–4), cooldown clock |
| `Scenes/UI/PlayerFrame/player_frames.gd` / `player_frame.gd` / `pixel_health_bar.gd` | VBoxContainer / PanelContainer / Control | Party frames (class-colored pixel panel, drawn health bar with damage chip + value text) driven by PlayerManager |
| `Scripts/Actors/actor_health_bar.gd` | Node2D (`ActorHealthBar`) | Enemy health bar above the Hurtbox, only visible while hurt; added in `Enemy._ready()` (bosses use `BossHealthUI` at the top of the screen) |

### Spell System (`Scripts/Spells/`)
`SpellData` (`.tres` in `Resources/Spells/Definitions/`) is composed of:
- **Targeting** (`Targeting/`): mouse, facing, self, closest enemy, closest ally
- **Delivery** (`Delivery/`): instant, projectile, placed, aura — `delivery.execute(caster, spell, origin, target_point)`
- **Shape** (`Shapes/`): point, circle, cone, line — finds targets by group (`affects_group`)
- **Effects** (`Effects/`): damage, heal, knockback, status, teleport. `EffectDamage` scales by the caster's `damage_multiplier` if it has one
- **Status** (`Status/`): `EffectStatus` applies a `StatusEffect` (`StatusDamageOverTime` → `StatusPoison` / `StatusBurn`, `StatusChill` slow, `StatusStealth`) to the target's `StatusHolder` child (created on demand). The holder owns the sprite's `self_modulate` (product of all `get_tint()`), and movement code multiplies speed by `StatusHolder.speed_multiplier()`. Statuses run on every peer; damage still counts only where `take_damage` is authoritative. Enemies/boss pick targets via `Perception.pick_target()` (line of sight through Environment, stealth ignored, 1s memory after losing sight). Casting a spell with `SpellData.breaks_stealth` ends stealth and gets the ambush multiplier (`player.gd rpc_cast_spell`)
- **Cosmetics** (`SpellCosmetics.gd`): one `color` tints everything; cast / travel / impact `SpellFXSheet`s (`Resources/Spells/FX/`), cast/impact SFX, impact sparks, `show_area` (splash-range flash via `SpellAreaFlash`), colored light flashes (`impact_light` sized by the shape, `cast_light`). Projectile scenes carry a PointLight2D tinted with the spell color. FX, telegraphs, area flashes and in-world bars are unshaded (`SpellFX.unshaded()`), so they stay bright in the dark

**Spell art pipeline**: `tools/spell_fx_gen/generate_spell_assets.py` (pure-stdlib Python) generates FX sheets (`Assets/Sprites/Spells/FX/`, grayscale), icons (`Assets/Sprites/Spells/Icons/`, 32×32 baked color, shown 1× on the 32×32 spell slots) and SFX (`Assets/Audio/SFX/Spells/`). FX sheets use only 5 gray levels; `Scenes/Attacks/spell_fx.gdshader` maps them to a ramp built from the spell color (`SpellFX.material_for()` caches one material per color). Edit the script and re-run to change art.

`SpellResolver.resolve_at()` runs shape → effects → impact cosmetics and is shared by all deliveries. Enemies and bosses use the same pipeline.

- Actors have a body-sized `Hurtbox` child (`Scripts/Actors/hurtbox.gd`, Area2D on the actor's layer). Shapes measure to `Hurtbox.closest_point_on()`, projectiles hit it via `area_entered`, projectiles spawn from the caster's own `CollisionShape2D` center (physics keeps it out of walls), and it's the eye/target point for line of sight. Actors without one fall back to `global_position` (feet).
- Monster detection radius comes from `MonsterData.detection_radius` (`MonsterData.apply_detection_radius()`); `PlayerDetectArea` is mask-only (layer 0).
- Spell bar tooltips: `SpellTooltip` (`Scenes/UI/SpellBar/spell_tooltip.gd`) from `SpellData.description` + `get_tooltip_stats()` (16px = 1 m). Shown by `SpellBar._update_tooltip()` via a per-frame rect test (not Godot's tooltip system).
- Shapes are geometry queries against groups, **not** physics bodies. `SpellShape.get_outline()` provides a polygon; `ShapeTelegraph` (`Scenes/Attacks/shape_telegraph.gd`) draws it. With *Debug → Visible Collision Shapes* on, every resolved shape briefly flashes yellow.
- `is_caster_anchored()` (cone, line): instant deliveries resolve these at the caster and use the aim only as direction.
- Projectiles stop at walls (Environment layer) unless `DeliveryProjectile.passes_through_walls`.
- `EffectTeleport` sweeps the target's collider and stops at `blocked_by` layers (default Environment).
- Boss attacks lock their aim when the telegraph starts; the telegraph fills up over `telegraph_time`, and leaving the drawn area dodges it.

### Dungeon Generation
`Scenes/World/dungeon_level/dungeon_level.tscn` is the level the lobby starts (`menu.tscn` → `level_scene`). `level_01.tscn` is a hand-made debug/test level and is no longer used by the menu.

`DungeonGenerator`:
1. Server rolls a seed and RPCs it (`rpc_generate`, call_local); every peer generates the identical layout locally. Rooms/enemies are not replicated.
2. Random walk on a grid (with backtracking) → entrance, `general_room_count` general rooms, boss room, exit. Only `rng` may be used (determinism).
3. Everything is on a 16px tile grid. Each room rolls its size (`general_room_min/max`, fixed entrance/exit/`boss_room_size`); each grid column/row is as wide/tall as its biggest room plus `SLOT_GAP`, rooms sit at a random offset in their slot. 3-wide corridors connect neighbors (straight if the rooms line up, else with a jog in the gap). Big general rooms can get 2–4 pillars.
4. `DungeonTiles` (`Scenes/World/Dungeon/dungeon_tiles.gd`) builds the TileSet in code and paints `Ground` / `Decor` / `Walls` TileMapLayers. Biome per floor (`biome_for_floor`: 1 grass, 2 sand, 3 stone, repeat): ground is stone slabs or plain grass/sand with dirt/mud patches; walls are always `Gray_Stone_Slabs` in 3/4 view (2-tile face + top above floor, thin rims elsewhere, black void). Wall tiles collide on Environment; the void side occludes light.
5. `DungeonAtmosphere`: CanvasModulate darkness + fog (`Scripts/Shaders/fog.gdshader` on a repeating Parallax2D) per biome, dust particles and god rays (`Scenes/Objects/god_ray.tscn`) per room; `DungeonTorch` wall torches / braziers cast shadows. Enemies and bosses carry a small shadowless `Glow` light. Godot applies at most 16 lights per drawn item, so the fog is split into pieces (world-UV mode of `fog.gdshader`) and tile layers use `rendering_quadrant_size = 8`; otherwise lights drop out (blink off). Line telegraphs (charges) fill along their length (`ShapeTelegraph.fill_axis`).
6. Enemies spread over general rooms' generated `EnemySpawnPoints`. Boss room: safe zone (`safe_zone_depth`, slab floor, braziers, rune line) at the entry side, boss (`boss_definitions[(floor-1) % n]`) on the far side, `BossArena` runs the fight; other doors of the boss room are kept out of the safe zone. Spawned nodes get explicit names (`Enemy_N`, `Boss`, `Summon_N`) so node paths match across peers.
7. Entrance `PlayerSpawnPoints` are handed to `PlayerSpawner`; the exit room's `StairsArea` (`StairsExit` + `StairsVisual`, built in code) → `level_complete` → menu starts a fresh dungeon one floor deeper.

**Floors**: `menu.gd current_floor` (1 on Start, +1 per descent, reset after a wipe) is sent with `start_game(floor)` and set on the level's `dungeon_level` before `add_child`; `level.gd _enter_tree` hands it to the generator before it generates. Enemy/boss `level` = floor → HP (`health_growth`) and spell damage (`damage_multiplier` from `damage_growth`) scale, boss attacks unlock by `min_level`, and rooms get +1 enemy every `extra_enemy_every_floors` floors (max `max_extra_enemies`). The level shows a "Floor N" banner and corner label.

`Room` (`Scenes/World/Rooms/room.gd`) is now a plain node created in code (`rect_tiles`, `door_cells`, spawn point containers).

**Bosses** (`Resources/Data/Monsters/Bosses/`): Bonecrusher (ogre: swipe, slam, charge; enraged: triple stomp, rockfall from floor 4), Orc Warchief (cleave, whirlwind combo, axe volley, summons adds at 70/35% HP, more from floor 4), Hexcaller (ranged orc shaman: hex volley, nova ring, meteors; enraged: nova storm, meteor storm). New bosses = a `BossDefinition` + attacks, no code.

### Multiplayer Sync Strategy
- **Position**: `target_position` synced via MultiplayerSynchronizer, interpolated by `ClientInterpolate()`
- **Animations / flip_h**: MultiplayerSynchronizer
- **Class data**: RPC (`sync_class`, `sync_class_to_remote`); lobby syncs via `sync_player_class`
- **Dungeon layout**: seed RPC, deterministic local generation
- **Enemies / boss**: server-authoritative. Every peer instances them at identical paths (deterministic generation); only the server runs AI, movement, `take_damage` and death. MultiplayerSynchronizer replicates `sync_position` (clients interpolate), `health` and `Sprite2D:flip_h`. Attacks (`rpc_cast_spell`, boss `rpc_begin_attack` with all aim points / `rpc_execute_attack`, `rpc_spawn_hazard`, `rpc_summon_circles` / `rpc_spawn_summons`, `rpc_enter_phase`), hit flashes and deaths (`rpc_die`) are RPC'd call_local. Boss arena sealing is `BossArena.rpc_seal` / `rpc_unseal` (server decides)
- **Downed / revive**: at 0 HP the owner sets `is_downed` (replicated, setter applies visuals on every peer): no movement/casting/damage, enemies ignore them (`Perception.is_targetable`). An ally within `REVIVE_RANGE` fills `revive_progress` (replicated, `ReviveBar` draws it) for `REVIVE_TIME` → revive at 30% HP. Stairs count only standing players. All players downed → `level.party_wiped(player_count)` (server; solo = "Game over", no revive bar) → menu `show_party_wiped` → `return_to_lobby` after 3s. A new level respawns everyone at full HP
- **Player health**: owner-authoritative. `take_damage`/`heal` only apply on the player's own peer (hits resolve on every peer, but only the owner sees the true position); `current_health` is replicated
- **Spell nodes** (projectiles, areas, FX) are parented to the caster's level (`SpellDelivery.world_of()`, group `level`), not the lobby `current_scene`
- **Interactable state** (door, bridge, pressure plate, chest, key_door): MultiplayerSynchronizer on `is_open` / `is_locked` / `locked_open` / `is_down`
- **Pushable objects**: Authority-request RPC system — clients request, server grants via `set_pushable_owner`

### Physics Layers
1. Environment  2. Player  3. Interactable  4. Enemy  5. Pushable

### Input Actions
`move_left`, `move_right`, `move_up`, `move_down`, `interact`, `spell_1`–`spell_4`

## Classes
| Class | HP | Speed | Spells | Status |
|-------|-----|-------|--------|--------|
| Druid | 100 | 125 | Placeholder (Fireball, Frostbolt, Arcane Explosion, Blink) | Active |
| Mage | 80 | 125 | Fireball (burn), Frostbolt (chill), Arcane Explosion, Blink | Active |
| Necromancer | 80 | 125 | Placeholder (same as Mage) | Active |
| Rogue | 90 | 145 | Slash, Poison Strike (DoT), Fan of Knives (spin around self), Stealth (ambush ×2) — all melee | Active |
| Hunter | — | — | — | Disabled |
| Priest | — | — | — | Disabled |
| Warrior | — | — | — | Disabled |

## Enemies
| Scene | Script | Notes |
|-------|--------|-------|
| `goblin_spear.tscn` | enemy.gd | Melee chaser, stabs with `enemy_spear_stab`, `goblin_spear_data.tres` |
| `spitter.tscn` | ranged_caster.gd | Ranged, casts `enemy_arcane_bolt`, `spitter_data.tres` |
| `boss.tscn` | boss.gd | Shared body; look, stats and attacks come from a `BossDefinition` (ogre / warchief / shaman) |

## Scene Layout
```
main_menu.tscn → menu.tscn (lobby) → dungeon_level.tscn
										├── PlayersContainer
										├── PlayerSpawner (MultiplayerSpawner)
										├── DungeonGenerator
										│   ├── Ground / Decor / Walls (TileMapLayers)
										│   ├── Room_x_y (entrance / general / boss (BossArena, Boss) / exit (StairsArea))
										│   ├── Decoration (torches, dust, god rays)
										│   └── Atmosphere (backdrop, CanvasModulate, Fog)
										└── UI (CanvasLayer)
											├── SpellBar
											└── PlayerFrames
```

## Player Variants
`player.tscn` is the base. `druid.tscn` and `wizard.tscn` inherit it and swap the Sprite2D texture. Mage, Necromancer and Rogue all use `wizard.tscn`; `apply_class_visuals()` swaps the skin at runtime.

## Known Issues / WIP
- Ally health bar panel (`player_frames.gd`) is work-in-progress
- Druid and Necromancer use Mage's spells as placeholders
- Enemies are not spawned via MultiplayerSpawner, so late joiners mid-level are not supported
- Enemies chase in a straight line (no navigation); pillars can block them
- `spawn_loot_box` is emitted by the boss but nothing listens yet
- No stat progression / XP system yet (enemies have `experience` but nothing consumes it)
- `backstab.tres` (melee) is not in any class kit; projectiles fired from stealth don't get the ambush bonus
