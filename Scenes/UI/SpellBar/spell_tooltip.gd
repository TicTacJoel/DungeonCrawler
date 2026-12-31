class_name SpellTooltip
extends PanelContainer

## Hover panel for a spell button: name (in the spell's color), description
## and a stats table (damage, range, area, mana, cooldown) built from
## SpellData.get_tooltip_stats(). Built in code and placed by SpellBar.

const WIDTH := 190
const TITLE_SIZE := 14
const TEXT_SIZE := 10
const BG_COLOR := Color(0.07, 0.06, 0.1, 0.96)
const TEXT_COLOR := Color(0.88, 0.87, 0.9)
const KEY_COLOR := Color(0.58, 0.56, 0.66)
const PADDING := 6

#------------------------------------------------------------------------------|
static func build(spell: SpellData) -> SpellTooltip:
	var accent: Color = spell.cosmetics.color if spell.cosmetics else Color.WHITE

	var tip := SpellTooltip.new()
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE # never steal hover from the buttons
	tip.custom_minimum_size.x = WIDTH
	var style := StyleBoxFlat.new()
	style.bg_color = BG_COLOR
	style.border_color = accent.darkened(0.25)
	style.set_border_width_all(2)
	style.set_content_margin_all(PADDING)
	tip.add_theme_stylebox_override("panel", style)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 4)
	tip.add_child(box)

	box.add_child(_label(spell.spell_name, TITLE_SIZE, accent))

	if spell.description != "":
		var description := _label(spell.description, TEXT_SIZE, TEXT_COLOR)
		description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		description.custom_minimum_size.x = WIDTH - PADDING * 2
		box.add_child(description)

	var line := ColorRect.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.color = accent.darkened(0.55)
	line.custom_minimum_size.y = 1
	box.add_child(line)

	var grid := GridContainer.new()
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 1)
	for row in spell.get_tooltip_stats():
		grid.add_child(_label(row[0], TEXT_SIZE, KEY_COLOR))
		grid.add_child(_label(row[1], TEXT_SIZE, Color.WHITE))
	box.add_child(grid)
	return tip

#------------------------------------------------------------------------------|
static func _label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label
