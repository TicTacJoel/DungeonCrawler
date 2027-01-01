extends Resource
class_name BossDefinition

## Everything that makes one boss different from another, applied to the
## shared boss.tscn at runtime (Boss.definition, picked per floor by the
## DungeonGenerator). Stats come from `monster_data` scaled by the boss'
## level; attacks unlock by level and by phase.

@export var display_name: String = "Boss"
@export var monster_data: MonsterData
@export var attacks: Array[BossAttackData] = []

@export_group("Sprite")
@export var texture: Texture2D
@export var hframes: int = 1
@export var vframes: int = 1
## Sprite center relative to the boss' feet (its origin).
@export var sprite_offset: Vector2 = Vector2(0, -24)
@export var sprite_scale: float = 1.0
@export var tint: Color = Color.WHITE
## Frame ranges (first, last) in the sheet.
@export var idle_frames: Vector2i = Vector2i(0, 0)
@export var walk_frames: Vector2i = Vector2i(0, 0)
@export var attack_frames: Vector2i = Vector2i(0, 0)
@export var anim_fps: float = 8.0

@export_group("Body")
@export var body_radius: float = 10.0
@export var body_height: float = 22.0
@export var hurtbox_size: Vector2 = Vector2(30, 40)
@export var hurtbox_offset: Vector2 = Vector2(0, -20)

@export_group("Behaviour")
## Ranged bosses keep about this distance to their target (0 = melee).
@export var keep_distance: float = 0.0
## Enrages below this health fraction (0 = never): faster, shorter
## cooldowns, phase 2 attacks unlocked.
@export_range(0.0, 1.0) var phase_two_threshold: float = 0.5
@export var phase_two_speed: float = 1.3
@export var phase_two_cooldown: float = 0.7
@export var phase_two_tint: Color = Color(1.35, 0.7, 0.65)
## Seconds the boss stands still after an attack (its punish window).
@export var recover_time: float = 0.5

@export_group("UI")
@export var bar_color: Color = Color(0.8, 0.2, 0.2)
