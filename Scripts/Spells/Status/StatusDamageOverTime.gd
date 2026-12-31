class_name StatusDamageOverTime
extends StatusEffect

## Damage every tick_interval (poison, burn). Tints the target's sprite and
## plays a small FX per tick. Subclasses only set their defaults.

@export var damage_per_tick: float = 4.0
@export var color: Color = Color.WHITE
## How strongly the target's sprite takes on `color` (0..1).
@export var tint_strength: float = 0.45
@export var tick_fx: SpellFXSheet
@export var tick_sfx: AudioStream

func get_tint() -> Color:
	return Color.WHITE.lerp(color, tint_strength)

func on_tick(target: Node, _source: Node) -> void:
	if target.has_method("take_damage"):
		target.take_damage(damage_per_tick)
	if not (target is Node2D and target.is_inside_tree()):
		return
	var at: Vector2 = Hurtbox.center_of(target)
	var world := SpellDelivery.world_of(target)
	if tick_fx:
		SpellFX.spawn(tick_fx, color, world, at, Vector2.ZERO, 0.5)
	if tick_sfx:
		var player := AudioStreamPlayer2D.new()
		player.stream = tick_sfx
		player.volume_db = -8.0
		player.pitch_scale = randf_range(0.9, 1.1)
		world.add_child(player)
		player.global_position = at
		player.play()
		player.finished.connect(player.queue_free)
