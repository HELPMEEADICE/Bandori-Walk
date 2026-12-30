extends Control
## Reusable native form controls. A missing setting is a missing capability.

const Ink = preload("res://scripts/ui/ink.gd")
const Switch = preload("res://scripts/ui/switch.gd")
const Plate = preload("res://scripts/ui/campus_sky.gd")

var ui: Variant
var skin: Ink
var mode := ""
var page := ""
var body: VBoxContainer
var scroller: ScrollContainer
var group: VBoxContainer
var section: VBoxContainer
var elements: Dictionary = {}
var groups: Dictionary = {}
var live_stats: Dictionary = {}
var live_values: Dictionary = {}
var _overview := {}
var _fold_key := ""
var _fold_icon: Control
var _dialog: Control
var _ask: Callable
var _numeric_limits := Vector2(INF, INF)


func read(key: String, fallback: Variant = null) -> Variant:
	if key == "sprint_multiplier":
		var walk: Variant = ui.get_setting("walk_speed")
		var sprint: Variant = ui.get_setting("sprint_speed")
		if walk == null or sprint == null or float(walk) <= 0.0:
			return fallback
		return float(sprint) / float(walk)
	return ui.get_setting(key, fallback)


func write(key: String, value: Variant) -> void:
	if key == "sprint_multiplier":
		ui.set_setting("sprint_speed", float(read("walk_speed")) * float(value))
	else:
		ui.set_setting(key, value)


func execute(id: String, arg: Variant = null) -> void:
	ui.command(id, arg)


func enabled(id: String) -> bool:
	return ui.can_do(id)


func register(id: String, node: Control) -> void:
	elements[id] = node
	node.set_meta("field", id)
	if group:
		groups[id] = group


func touch_ui()->bool:
	return "controls" in ui.host and ui.host.controls.touch

func _row(height := 32.0, gap := 8.0) -> HBoxContainer:
	var row := skin.hbox(gap)
	row.custom_minimum_size.y = skin.px(maxf(46.,height) if touch_ui() else height)
	group.add_child(row)
	return row


func _row_title(row: HBoxContainer, title: String, color := Ink.TEXT) -> Label:
	var caption := skin.label(title, 14.0, color, false, true)
	caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(caption)
	return caption


func finish_group() -> void:
	if group and group.get_child_count() == 0:
		section.hide()


func fold(id: String, collapsed := false) -> void:
	finish_group()
	_fold_key = mode + "/" + page + "/" + id
	section = skin.vbox(5)
	body.add_child(section)
	var title := tr("GROUP_" + id.to_upper())
	var head := skin.button("", Callable(), "fold", 27)
	head.accessibility_name = title
	head.set_meta("group", id)
	var h := skin.hbox(10)
	head.add_child(h)
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.add_child(skin.label(title, 13.0, Ink.MINT, true))
	var rule := skin.rule()
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(rule)
	_fold_icon = skin.glyph("down", Ink.SOFT, 13)
	h.add_child(_fold_icon)
	section.add_child(head)
	group = skin.vbox(3)
	group.set_meta("head", head)
	section.add_child(group)
	group.visible = not bool(ui.folds.get(_fold_key, collapsed))
	_fold_icon.glyph = "down" if group.visible else "right"
	head.pressed.connect(_toggle_group.bind(group, _fold_icon, _fold_key))


func _toggle_group(box: VBoxContainer, icon: Control, key: String) -> void:
	box.visible = not box.visible
	icon.glyph = "down" if box.visible else "right"
	icon.queue_redraw()
	ui.folds[key] = not box.visible


func note(key: String, info: Dictionary = {}) -> void:
	group.add_child(skin.label(tr(key).format(info), 13.0, Ink.SOFT, false, true))


func action(id: String, key := "", glyph := "", style := "normal", arg: Variant = null) -> Button:
	if not enabled(id):
		return null
	var label_key := key if not key.is_empty() else "CMD_" + id.to_upper()
	var b := skin.button(tr(label_key), execute.bind(id, arg), style, 37, 14, glyph)
	group.add_child(b)
	register(id, b)
	return b


func pair(id_left: String, id_right: String) -> void:
	if not (enabled(id_left) or enabled(id_right)):
		return
	var row := _row(36)
	for id in [id_left, id_right]:
		if enabled(id):
			var b := skin.button(tr("CMD_" + id.to_upper()), execute.bind(id), "normal", 36, 13.5)
			row.add_child(b)
			register(id, b)


func toggle(id: String, title := "") -> void:
	if read(id) == null:
		return
	var name_text := tr(title if not title.is_empty() else "SET_" + id.to_upper())
	var row := _row(31)
	_row_title(row, name_text)
	var sw := Switch.new(bool(read(id)), name_text, skin.u)
	sw.toggled.connect(func(on: bool): write(id, on))
	row.add_child(sw)
	register(id, sw)


func _format_scalar(value: float, unit: String, digits: int) -> String:
	if unit == "percent_points":
		return "%d%%" % roundi(value)
	if unit == "%":
		return "%d%%" % roundi(value * 100)
	if unit == "clock":
		return Ink.time_text(value)
	var display := String.num(value, digits)
	if unit.is_empty() or unit in ["°", "×"]:
		return display + unit
	return display + " " + unit


func slider(id: String, low: float, high: float, step: float, unit := "", digits := 2, live := false) -> void:
	if read(id) == null:
		return
	var actual := float(read(id))
	var row := _row(34, 7)
	var name_text := tr("SET_" + id.to_upper())
	_row_title(row, name_text)
	var bar := HSlider.new()
	bar.min_value = minf(low, actual)
	bar.max_value = maxf(high, actual)
	bar.step = step
	bar.set_value_no_signal(actual)
	bar.scrollable = false
	bar.custom_minimum_size = Vector2(skin.px(126), skin.px(43 if touch_ui() else 24))
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	bar.accessibility_name = name_text
	bar.tooltip_text = name_text
	row.add_child(bar)
	var value: Control
	if unit == "clock":
		value = skin.label(_format_scalar(actual, unit, digits), 13.0, Ink.SOFT)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	else:
		value = skin.button(_format_scalar(actual, unit, digits), _edit_value.bind(bar, unit, digits), "ghost", 27, 13.0)
		value.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value.size_flags_horizontal = Control.SIZE_SHRINK_END
		value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		value.tooltip_text = tr("EDIT_VALUE").format({"label": name_text})
		value.accessibility_name = value.tooltip_text
		value.add_theme_color_override("font_color", Ink.SOFT)
		value.add_theme_stylebox_override("normal", skin.box(Ink.INVISIBLE, 6, 2, 0))
		value.add_theme_stylebox_override("hover", skin.box(Color(Ink.MINT, 0.1), 6, 2, 0))
		value.add_theme_stylebox_override("focus", skin.box(Ink.INVISIBLE, 6, 2, 0, Color(Ink.MINT, 0.5)))
		value.add_theme_stylebox_override("pressed", skin.box(Color(Ink.MINT, 0.18), 6, 2, 0))
		value.set_meta("edit_value", id)
	value.custom_minimum_size.x = skin.px(68)
	row.add_child(value)
	bar.value_changed.connect(_slide_changed.bind(id, value, unit, digits))
	register(id, bar)
	if live or id in ["year","month","date_day","rain", "rain_speed", "cloud", "wetness", "puddles", "fog_density", "wind_direction", "wind_speed", "sun_azimuth", "sun_elevation"]:
		live_values[id] = [bar, value, unit, digits]


func _edit_value(bar: HSlider, unit: String, digits: int) -> void:
	var factor := 100.0 if unit == "%" else 1.0
	var args := {
		"label": bar.accessibility_name,
		"min": _format_scalar(bar.min_value, unit, digits),
		"max": _format_scalar(bar.max_value, unit, digits),
	}
	var title := tr("VALUE_RANGE").format(args)
	var old_value := String.num(bar.value * factor, 0 if unit == "%" else digits)
	dialog(title, _apply_value.bind(bar, factor), "MENU_APPLY", false, true, old_value, Vector2(bar.min_value * factor, bar.max_value * factor))


func _apply_value(text: String, bar: HSlider, multiplier: float) -> void:
	bar.value = text.replace(",", ".").to_float() / multiplier


func _slide_changed(value: float, id: String, label: Control, unit: String, digits: int) -> void:
	write(id, value)
	var effective := float(read(id, value))
	label.text = _format_scalar(effective, unit, digits)
	if not is_equal_approx(value, effective):
		var slider_node: HSlider = elements[id]
		slider_node.set_value_no_signal(effective)
	if id in ["sprint_speed", "walk_speed", "sprint_multiplier"]:
		poll()


func color_editor(id: String) -> void:
	if not read(id) is Color:
		return
	var actual: Color = read(id)
	var name_text := tr("SET_" + id.to_upper())
	var row := _row(33, 8)
	_row_title(row, name_text)
	var swatch := skin.panel(skin.box(actual, 6, 10, 0, Color(Ink.TEXT, 0.3)))
	swatch.custom_minimum_size = Vector2(skin.px(50), skin.px(20))
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(swatch)
	var value := skin.button("#" + actual.to_html(false).to_upper(), Callable(), "normal", 29, 13)
	value.custom_minimum_size.x = skin.px(110)
	value.accessibility_name = name_text
	value.size_flags_horizontal = Control.SIZE_SHRINK_END
	row.add_child(value)
	register(id, value)
	var table := skin.vbox(4)
	table.hide()
	group.add_child(table)
	value.pressed.connect(func(): table.visible = not table.visible)
	for index in 3:
		var line := skin.hbox(6)
		var channel := tr(["COLOR_RED", "COLOR_GREEN", "COLOR_BLUE"][index])
		line.add_child(skin.label(channel, 13, Ink.SOFT))
		var bar := HSlider.new()
		bar.min_value = 0
		bar.max_value = 255
		bar.step = 1
		bar.set_value_no_signal(roundi(actual[index] * 255))
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.custom_minimum_size.y = skin.px(21)
		bar.accessibility_name = channel
		bar.scrollable = false
		bar.value_changed.connect(_channel_changed.bind(index, id, value, swatch))
		line.add_child(bar)
		table.add_child(line)


func _channel_changed(raw: float, index: int, id: String, button: Button, swatch: PanelContainer) -> void:
	var result: Color = read(id)
	result[index] = raw / 255.0
	button.text = "#" + result.to_html(false).to_upper()
	swatch.add_theme_stylebox_override("panel", skin.box(result, 6, 10, 0, Color(Ink.TEXT, 0.3)))
	write(id, result)


func choices(id: String, names: Array, values: Array = []) -> void:
	var current: Variant = read(id)
	if current == null or names.is_empty():
		return
	if values.is_empty():
		values = range(names.size())
	var row := _row(37)
	var label := tr("SET_" + id.to_upper())
	_row_title(row, label)
	var option := OptionButton.new()
	option.accessibility_name = label
	option.tooltip_text = label
	option.custom_minimum_size = Vector2(skin.px(156), skin.px(32))
	option.size_flags_horizontal = Control.SIZE_SHRINK_END
	option.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	option.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	option.add_theme_font_size_override("font_size", skin.px(14))
	option.get_popup().theme = skin.theme
	var selected := -1
	for i in names.size():
		option.add_item(str(names[i]))
		if str(values[i]) == str(current):
			selected = i
	option.set_meta("values", values)
	option.select(selected)
	option.item_selected.connect(func(index: int): write(id, values[index]))
	row.add_child(option)
	register(id, option)


func indexed(id: String, key: String, count: int) -> void:
	var names := []
	for i in count:
		names.append(tr(key + str(i)))
	choices(id, names)


func tiles(id: String, names: Array, values: Array, icons: Array = [], columns := 2) -> void:
	var current: Variant = read(id)
	if current == null or names.is_empty():
		return
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", skin.px(6))
	grid.add_theme_constant_override("v_separation", skin.px(6))
	group.add_child(grid)
	register(id, grid)
	for i in names.size():
		var selected := str(values[i]) == str(current)
		var style := "selected" if selected else "normal"
		var icon := str(icons[i]) if i < icons.size() else ""
		var b := skin.button(str(names[i]), write.bind(id, values[i]), style, 38, 14, icon)
		b.set_meta("value", values[i])
		grid.add_child(b)


func data(keys: Array) -> void:
	for id in keys:
		var row := _row(26, 8)
		var name_text := tr("STAT_" + str(id).to_upper())
		var n := _row_title(row, name_text, Ink.SOFT)
		n.size_flags_stretch_ratio = 0.82
		var v := skin.label("", 14.0, Ink.TEXT, false, true)
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		v.size_flags_stretch_ratio = 1.18
		v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(v)
		live_stats[id] = v
		register("stat_" + str(id), v)


func _whole_count(value: float) -> String:
	if not is_finite(value) or value < 0:
		return tr("MENU_UNKNOWN")
	var digits := str(roundi(value))
	for i in range(digits.length()-3, 0, -3):
		digits = digits.insert(i,",")
	return digits


func format_metric(id: String) -> String:
	var raw: Variant = _overview.get(id)
	if id == "version" and raw == null:
		raw = ProjectSettings.get_setting("application/config/version")
	elif id == "godot" and raw == null:
		raw = Engine.get_version_info().string
	elif id == "focal":
		var vfov: Variant = read("fov")
		if vfov != null and float(vfov) > 0 and ui.ui_size.x > 0:
			var aspect: float = ui.ui_size.y / ui.ui_size.x
			return "%.1f mm" % (18 * aspect / tan(deg_to_rad(float(vfov)) / 2.0))
	elif id in ["school", "hour", "weather", "fov"] and raw == null:
		raw = read(id)
	if raw == null or str(raw).is_empty():
		return tr("MENU_UNKNOWN")
	if id in ["building", "object_building"] and str(raw).to_lower() in ["site", "outdoor", "grounds", "outdoors"]:
		return tr("MENU_OUTSIDE")
	if id == "lift_queue" and str(raw) == "[]":
		return tr("MENU_NONE")
	if raw is Vector3:
		return "%.2f, %.2f, %.2f" % [raw.x, raw.y, raw.z]
	if raw is Array or raw is PackedStringArray:
		return ", ".join(raw) if not raw.is_empty() else tr("MENU_NONE")
	if id == "school" and str(raw).to_upper() in Ink.SCHOOLS:
		return tr("SCHOOL_" + str(raw).to_upper())
	if id == "lift_state":
		var lift_key := str(raw).to_upper()
		if not lift_key.begins_with("LIFT_"):
			lift_key = "LIFT_" + lift_key
		if tr(lift_key) != lift_key:
			return tr(lift_key)
	if id == "door_state":
		var door_key := str(raw).to_upper().trim_prefix("DOOR_")
		if raw is bool:
			door_key = "OPEN" if raw else "CLOSED"
		if tr("DOOR_" + door_key) != "DOOR_" + door_key:
			return tr("DOOR_" + door_key)
	if raw is int or raw is float:
		if not is_finite(float(raw)):
			return tr("MENU_UNKNOWN")
		if id in ["draw_calls", "objects", "triangles", "nodes", "resources"]:
			return _whole_count(float(raw))
		if float(raw) < 0 and (id.ends_with("_ms") or id.ends_with("_mb") or id == "fps"):
			return tr("MENU_UNKNOWN")
		match id:
			"hour", "sunrise", "sunset":
				return Ink.time_text(float(raw))
			"weather":
				if int(raw) in range(13):
					return tr("WEATHER_" + str(int(raw)))
			"focus_m":return "%.2f m" % float(raw)
			"actual_scale":return "%.0f%%" % (100.*float(raw))
			"fov":
				return String.num(float(raw), 1) + "°"
			"fps":
				return tr("FPS_FORMAT").format({"value": roundi(float(raw))})
		if id.ends_with("_ms"):
			return "%.2f ms" % float(raw)
		if id.ends_with("_mb"):
			return "%.1f MB" % float(raw)
	return tr(str(raw))


func poll() -> void:
	if elements.has("fsr2"):elements.fsr2.set_pressed_no_signal(bool(read("fsr2")))
	if elements.has("quality"):
		var quality: OptionButton = elements.quality
		var selected: int = quality.get_meta("values").find(read("quality"))
		if selected >= 0 and quality.selected != selected:
			quality.select(selected)
	if not live_stats.is_empty():
		_overview = ui.host.overview()
		for id in live_stats:
			var label: Label = live_stats[id]
			if is_instance_valid(label):
				label.text = format_metric(id)
	for id in live_values:
		var item: Array = live_values[id]
		var bar: HSlider = item[0]
		if is_instance_valid(bar) and not (bar.has_focus() and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)):
			var current := float(read(id))
			if id == "sprint_multiplier":
				var walk := float(read("walk_speed"))
				bar.set_block_signals(true)
				bar.min_value = 1.0 / walk
				bar.max_value = 14.0 / walk
				bar.set_block_signals(false)
			bar.set_value_no_signal(current)
			item[1].text = _format_scalar(current, item[2], item[3])


func dismiss() -> bool:
	if is_instance_valid(_dialog):
		_dialog.hide()
		_dialog.queue_free()
		_dialog = null
		_ask = Callable()
		return true
	return false


func _accept() -> void:
	var action_cb := _ask
	dismiss()
	if action_cb.is_valid():
		action_cb.call()


func dialog(title: String, callback: Callable, submit := "MENU_CONFIRM", danger := false, edit := false, initial := "", numeric_limits := Vector2(INF, INF)) -> void:
	dismiss()
	_numeric_limits = numeric_limits
	_dialog = ColorRect.new()
	_dialog.color = Color("02081798")
	add_child(_dialog)
	_dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_dialog.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var card := skin.panel(skin.box(Ink.INK, 16, 24, 23, Ink.RULE, true))
	card.custom_minimum_size.x = skin.px(404)
	center.add_child(card)
	var content := skin.vbox(18)
	card.add_child(content)
	content.add_child(skin.label(title, 17, Ink.TEXT, true, true))
	var input: LineEdit
	if edit:
		input = LineEdit.new()
		input.text = initial
		input.max_length = 42
		input.placeholder_text = title if _numeric_limits.is_finite() else tr("BOOKMARK_NAME")
		input.accessibility_name = input.placeholder_text
		input.select_all_on_focus = true
		content.add_child(input)
		_ask = _text_accept.bind(input, callback)
		input.text_submitted.connect(func(_t: String): _text_accept(input, callback))
		input.grab_focus.call_deferred()
	else:
		_ask = callback
	var row := skin.hbox(10)
	row.add_child(skin.button(tr("MENU_CANCEL"), dismiss, "normal", 39))
	row.add_child(skin.button(tr(submit), _text_accept.bind(input, callback) if edit else _accept, "danger" if danger else "primary", 39))
	content.add_child(row)


func _text_accept(input: LineEdit, callback: Callable) -> void:
	var val := input.text.strip_edges()
	if _numeric_limits.is_finite():
		var number := val.replace(",", ".")
		if not number.is_valid_float() or not is_finite(number.to_float()) or number.to_float() < _numeric_limits.x - 0.000001 or number.to_float() > _numeric_limits.y + 0.000001:
			ui.toast("MSG_INVALID_VALUE")
			input.grab_focus()
			input.select_all()
			return
	elif val.is_empty():
		ui.toast("MSG_INVALID_NAME")
		input.grab_focus()
		return
	dismiss()
	callback.call(val)
