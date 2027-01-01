extends Resource
class_name BossAttackData

## One entry in a boss's attack repertoire. The damage itself is a normal
## SpellData (same pipeline as player spells); `pattern` decides how the
## boss uses it:
##  - SINGLE: one telegraphed cast at the target (or itself, is_self_centered)
##  - COMBO: SINGLE repeated `count` times, re-aiming with shorter wind-ups
##  - RING: `count` projectiles in every direction
##  - VOLLEY: `count` projectiles fanned toward the target (`spread_degrees`)
##  - CHARGE: telegraphed line (spell shape must be a ShapeLine), then the
##    boss dashes along it
##  - HAZARD: `count` telegraphed impacts around the players; the boss keeps
##    moving while they come down
##  - SUMMON: calls `count` enemies from `summon_scenes` (no spell needed)
## `min_level` / `min_phase` unlock attacks deeper in the dungeon or once the
## boss enrages. With `trigger_at_health` set the attack is not in the
## normal rotation: it fires once each time health drops below a fraction.

enum Pattern { SINGLE, COMBO, RING, VOLLEY, CHARGE, HAZARD, SUMMON }

@export var attack_name: String = "Attack"
@export var min_level: int = 1
## 1 = always, 2 = only after the boss enrages (BossDefinition.phase_two_threshold).
@export_range(1, 2) var min_phase: int = 1

## The actual attack, expressed as a normal SpellData resource so it goes
## through the same SpellResolver/effects/cosmetics pipeline as player spells.
@export var spell: SpellData
@export var pattern: Pattern = Pattern.SINGLE

## How long the boss telegraphs (stands still, plays a warning) before impact.
@export var telegraph_time: float = 0.6
## Cooldown before this specific attack (or another) can be used again.
@export var cooldown: float = 2.5
## true = area-effect centered on the boss itself (a slam). false = aimed at
## the current target's position (a melee swipe).
@export var is_self_centered: bool = false
## Relative chance to be picked among the usable attacks.
@export var weight: float = 1.0

@export_group("Pattern")
## COMBO hits, RING / VOLLEY projectiles, HAZARD impacts, SUMMON adds.
@export var count: int = 1
## VOLLEY: total angle of the fan.
@export var spread_degrees: float = 40.0
## HAZARD: impacts land within this distance of a player.
@export var hazard_radius: float = 64.0
## CHARGE: dash speed in px/s (the distance is the ShapeLine's length).
@export var charge_speed: float = 380.0
## SUMMON: enemy scenes to pick from.
@export var summon_scenes: Array[PackedScene] = []
## Fire once whenever health drops below each fraction, e.g. [0.7, 0.35].
@export var trigger_at_health: Array[float] = []

#------------------------------------------------------------------------------|
## Non-locking attacks don't stop the boss: it keeps moving while they resolve.
func locks_boss() -> bool:
	return pattern != Pattern.HAZARD and pattern != Pattern.SUMMON
