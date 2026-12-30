extends Button

const Ink = preload("res://scripts/ui/ink.gd")
var u := 1.0

func _init(state: bool, title: String, scale_factor: float) -> void:
	u = scale_factor
	accessibility_name = title
	tooltip_text = title
	toggle_mode = true
	button_pressed = state
	custom_minimum_size = Vector2(roundf(44 * u), roundf(30 * u))
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	size_flags_horizontal = Control.SIZE_SHRINK_END
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state_name in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		add_theme_stylebox_override(state_name, StyleBoxEmpty.new())


func _draw() -> void:
	var on := button_pressed
	var color := Ink.MINT if on else Color("3a4c69")
	if is_hovered():
		color = color.lightened(0.1)
	var r := 9.5 * u
	var a := Vector2(size.x * 0.5 - 8.5 * u, size.y * 0.5)
	var b := Vector2(size.x * 0.5 + 8.5 * u, size.y * 0.5)
	if has_focus() and not is_hovered():
		draw_circle(a, r + 2.8 * u, Ink.BLUE, true, -1, true)
		draw_circle(b, r + 2.8 * u, Ink.BLUE, true, -1, true)
		draw_line(a, b, Ink.BLUE, 2 * (r + 2.8 * u), true)
	draw_circle(a, r, color, true, -1, true)
	draw_circle(b, r, color, true, -1, true)
	draw_line(a, b, color, 2 * r, true)
	draw_circle(b if on else a, r * 0.66, Ink.INK if on else Ink.TEXT, true, -1, true)
