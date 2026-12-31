extends HBoxContainer

@export var spell_button_scene: PackedScene

var spell_buttons: Array[SpellButton] = []
var current_spells: Array[SpellData] = []
var local_player: Node = null

## Hover panel for the button under the mouse (see _update_tooltip()).
var _tooltip: SpellTooltip
var _tooltip_button: SpellButton
const TOOLTIP_GAP := 4.0

#------------------------------------------------------------------------------|
func _ready():
	add_to_group("spell_bar")
	print("Spellbar: Ready and waiting for setup")

#------------------------------------------------------------------------------|
func setup_spells(spells: Array[SpellData], player: Node = null):
	print("Spellbar: Setting up ", spells.size(), " spells")
	
	# Store player reference
	if player:
		local_player = player
		print("Spellbar: Stored player reference: ", player.owner_id)
	else: 
		var players = get_tree().get_nodes_in_group("player")
		if players.size() > 0:
			local_player = players[0]
			print("Spellbar: Found player in group: ", local_player.owner_id)
	
	# Clear existing buttons
	for button in spell_buttons:
		button.queue_free()
	spell_buttons.clear()
	
	current_spells = spells
	
	# Create buttons for each spell (max 4)
	for i in range(min(4, spells.size())):
		var spell_button = _create_spell_button(spells[i], i + 1)
		add_child(spell_button)
		spell_buttons.append(spell_button)
		print("Spellbar: Created button for spell ", spells[i].spell_name)

#------------------------------------------------------------------------------|
func _create_spell_button(spell: SpellData, hotkey: int) -> SpellButton:
	var button: SpellButton
	
	if spell_button_scene:
		button = spell_button_scene.instantiate()
	else:
		button = SpellButton.new()
	
	button.setup(spell, hotkey)
	button.spell_cast.connect(_on_spell_cast)
	
	return button

#------------------------------------------------------------------------------|
func _on_spell_cast(spell_index: int):
	if spell_index < 0 or spell_index >= current_spells.size():
		print("Spellbar: Invalid spell index ", spell_index)
		return
	
	if local_player and local_player.has_method("cast_spell"):
		local_player.cast_spell(spell_index)
		print("Spellbar: Cast spell ", spell_index, " (", current_spells[spell_index].spell_name, ")")
	else:
		print("Spellbar: No local player found to cast spell")

#------------------------------------------------------------------------------|
func start_cooldown(spell_index: int, cooldown_time: float):
	if spell_index >= 0 and spell_index < spell_buttons.size():
		spell_buttons[spell_index].start_cooldown(cooldown_time)

#------------------------------------------------------------------------------|
func _process(_delta: float) -> void:
	_update_tooltip()

#------------------------------------------------------------------------------|
## Shows a SpellTooltip above the hovered spell button. Hover is found by a
## plain rect test instead of mouse_entered / Godot's tooltip system, so it
## works whatever else in the UI receives the mouse.
func _update_tooltip() -> void:
	var mouse := get_global_mouse_position()
	var hovered: SpellButton = null
	for button in spell_buttons:
		if is_instance_valid(button) and button.is_visible_in_tree() and button.spell_data \
				and button.get_global_rect().has_point(mouse):
			hovered = button
			break

	if hovered == _tooltip_button:
		return
	_tooltip_button = hovered
	if is_instance_valid(_tooltip):
		_tooltip.queue_free()
	_tooltip = null
	if not hovered:
		return

	_tooltip = SpellTooltip.build(hovered.spell_data)
	_tooltip.top_level = true # containers don't lay out top-level children
	_tooltip.z_index = 100
	add_child(_tooltip)
	_tooltip.reset_size()
	var tip_size := _tooltip.get_combined_minimum_size()
	var rect := hovered.get_global_rect()
	var pos := Vector2(rect.get_center().x - tip_size.x * 0.5, rect.position.y - tip_size.y - TOOLTIP_GAP)
	var screen := get_viewport_rect().size
	pos.x = clampf(pos.x, 2.0, screen.x - tip_size.x - 2.0)
	pos.y = clampf(pos.y, 2.0, screen.y - tip_size.y - 2.0)
	_tooltip.global_position = pos

#------------------------------------------------------------------------------|
func _input(event):
	if event.is_action_pressed("spell_1"):
		_on_spell_cast(0)
	elif event.is_action_pressed("spell_2"):
		_on_spell_cast(1)
	elif event.is_action_pressed("spell_3"):
		_on_spell_cast(2)
	elif event.is_action_pressed("spell_4"):
		_on_spell_cast(3)
