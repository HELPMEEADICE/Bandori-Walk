extends CanvasLayer
## Entry point for the in-game UI. The host owns input capture, state, and world simulation.

const Ink = preload("res://scripts/ui/ink.gd")
const Plate = preload("res://scripts/ui/campus_sky.gd")
const Deck = preload("res://scripts/ui/deck.gd")
const LIFT_PROMPTS := ["ACTION_CALL_ELEVATOR", "ACTION_CALL_UP", "ACTION_CALL_DOWN", "ACTION_SELECT_FLOOR", "ACTION_OPEN_ELEVATOR", "ACTION_CLOSE_ELEVATOR"]
const CATALOGS := {
	"zh_CN": preload("res://localization/zh_CN.po"),
	"ja": preload("res://localization/ja.po"),
	"en": preload("res://localization/en.po"),
	"ko": preload("res://localization/ko.po")
}

var host: Node
var mode := ""
var page := ""
var language := "zh_CN"
var skin: Ink
var ui_size := Vector2.ZERO
var deck: Deck
var scrolls: Dictionary = {}
var folds: Dictionary = {}
var last_debug := "overview"
var search_text := ""
var jump_target := ""
var _canvas: Control
var _grid: Plate
var _dot: Plate
var _hint: HBoxContainer
var _hint_mount: CenterContainer
var _key: Label
var _action: Label
var _notice: PanelContainer
var _message: Label
var _notice_time := 0.0
var _notice_key := ""
var _notice_args := {}
var _prompt_key := ""
var _prompt_args := {}
var _load_group: CanvasGroup
var _load: Plate
var _load_label: Label
var _load_school := ""
var _progress := 0.0
var _poll := 0.0
var _queued := false
var _ready_for_ui := false
var _loaded_once := false
var _fade_in: Tween
var _fade_out: Tween
var _outgoing: Control


func setup(p_host: Node) -> void:
	if _ready_for_ui:
		return
	host = p_host
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 80
	for catalog in CATALOGS.values():
		TranslationServer.add_translation(catalog)
	_ready_for_ui = true
	get_viewport().size_changed.connect(refresh)
	_redraw()


func get_setting(key: String, fallback: Variant = null) -> Variant:
	var value: Variant = host.get_value(key)
	return fallback if value == null else value


func set_setting(key: String, value: Variant) -> void:
	host.set_value(key, value)
	if key in ["hud", "prompts", "grid"]:
		_update_hud()
	elif key in ["language", "ui_scale", "motion_preset", "quality", "weather", "season", "sun_manual", "player_mode", "inspector", "resolution", "fullscreen", "msaa", "taa", "free_camera", "fsr2", "fsr", "fxaa"]:
		refresh()


func can_do(action: String) -> bool:
	return not action in get_setting("disabled_actions", [])


func command(id: String, arg: Variant = null) -> void:
	if not can_do(id):
		return
	if id in ["gate", "school", "reload"]:
		close()
	host.perform(id, arg)
	if id in ["reset_keys", "reset_lighting", "reset_time", "reset_weather", "reset_all", "save_bookmark", "rename_bookmark", "delete_bookmark", "goto_bookmark", "teleport", "coordinates", "back", "rebind"]:
		refresh()


func is_open() -> bool:
	return not mode.is_empty()


func toggle_pause() -> void:
	if mode == "loading":
		return
	if mode == "pause":
		if is_instance_valid(deck) and deck.dismiss():
			return
		if page != "home":
			show_pause()
		else:
			close()
	else:
		show_pause()


func toggle_debug() -> void:
	if mode == "loading":
		return
	if mode == "debug":
		close()
	else:
		show_debug("")


func show_pause(next_page := "home") -> void:
	if mode != "loading":
		_enter("pause", next_page)


func show_debug(next_page := "overview") -> void:
	if mode == "loading":
		return
	if next_page.is_empty():
		next_page = str(get_setting("debug_page", last_debug))
	if not next_page in Deck.TABS:
		next_page = "overview"
	last_debug = next_page
	if get_setting("debug_page") != null:
		set_setting("debug_page", next_page)
	_enter("debug", next_page)


func close() -> void:
	_enter("", "")


func show_loading(school: String, progress := 0.0) -> void:
	var rebuild := mode != "loading" or school != _load_school
	_load_school = school.to_upper()
	_progress = clampf(progress, 0.0, 1.0)
	if rebuild:
		_enter("loading", "")
	elif is_instance_valid(_load):
		_update_load()


func _enter(next_mode: String, next_page: String) -> void:
	if is_instance_valid(deck):
		deck.save_scroll()
	var mode_changed := mode != next_mode
	mode = next_mode
	page = next_page
	search_text = ""
	if mode_changed:
		host.perform("ui_mode", mode)
	# A paused world keeps the last hit. Resume must restore its prompt
	# even when the camera and the interaction key are unchanged.
	if mode == "loading":
		_prompt_key = ""
		_prompt_args = {}
	refresh()


func refresh() -> void:
	if not _ready_for_ui or _queued:
		return
	_queued = true
	_redraw.call_deferred()


func prompt(key: String, params: Dictionary = {}) -> void:
	if key == _prompt_key and params == _prompt_args:
		return
	_prompt_key = key
	_prompt_args = params.duplicate()
	if _ready_for_ui:
		_update_hud()


func toast(key: String, params: Dictionary = {}, seconds := 2.4) -> void:
	_notice_time = seconds
	_notice_key = key
	_notice_args = params.duplicate()
	if _ready_for_ui:
		_update_notice()


func _locale() -> String:
	var code := str(get_setting("language", ""))
	if code in CATALOGS:
		return code
	code = OS.get_locale_language()
	return code if code in CATALOGS else "zh_CN"


func _retire_canvas() -> void:
	if _fade_in and _fade_in.is_valid():
		_fade_in.kill()
	if mode == "loading" and is_instance_valid(_outgoing):
		if _fade_out and _fade_out.is_valid():
			_fade_out.kill()
		_outgoing.queue_free()
		_outgoing = null
	if not is_instance_valid(_canvas):
		return
	if _canvas.get_meta("mode", "") == "loading" and mode != "loading":
		# Retain only the 2D loading plate during the reveal. No campus resources
		# are captured or retained, and rapid school switches cancel this tween.
		_outgoing = _canvas
		_outgoing.z_index = 5
		_outgoing.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if is_instance_valid(_load):
			_load.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade_out = _outgoing.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_fade_out.tween_property(_load_group, "self_modulate:a", 0.0, 0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_fade_out.tween_callback(_outgoing.queue_free)
	else:
		_canvas.hide()
		_canvas.queue_free()


func _redraw() -> void:
	_queued = false
	if not is_inside_tree() or not _ready_for_ui:
		return
	if is_instance_valid(deck):
		deck.save_scroll()
		deck = null
	var show_transition: bool = mode == "loading" and _loaded_once and is_instance_valid(_canvas) and _canvas.get_meta("mode", "") != "loading"
	_retire_canvas()
	var next_language := _locale()
	ui_size = get_viewport().get_visible_rect().size
	var safe := Rect2(Vector2.ZERO,ui_size)
	if host and "controls" in host and host.controls.touch and is_open():
		safe = host.controls.safe_rect()
		ui_size = safe.size
	var base := clampf(minf(ui_size.x / 1280.0, ui_size.y / 740.0), 0.7, 2.5)
	var limit := minf(ui_size.x / 630.0, ui_size.y / 458.0)
	if host and "controls" in host and host.controls.touch:base = minf(limit,ui_size.y / 535.)
	var ui_scale := clampf(base * float(get_setting("ui_scale", 1.0)), 0.65, maxf(0.65, limit))
	if not skin or language != next_language or not is_equal_approx(skin.u, ui_scale):
		language = next_language
		TranslationServer.set_locale(language)
		skin = Ink.new(language, ui_scale)
	_canvas = Control.new()
	_canvas.name = "BandoriWalk"
	_canvas.set_meta("mode", mode)
	_canvas.theme = skin.theme
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_canvas.position = safe.position
	_canvas.size = safe.size
	_create_hud()
	if mode == "loading":
		_create_loading()
		_loaded_once = true
		if show_transition:
			_load_group.self_modulate.a = 0.0
			_fade_in = _canvas.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			_fade_in.tween_property(_load_group, "self_modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	elif is_open():
		deck = Deck.new()
		_canvas.add_child(deck)
		deck.present(self)
	_create_notice()
	_update_hud()
	_update_notice()


func _add_center(node: Control, ratio: float, width: float, offset_y := 0.0, owner_rect: Control = null) -> CenterContainer:
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if owner_rect:
		owner_rect.add_child(center)
	else:
		_canvas.add_child(center)
	center.anchor_top = ratio
	center.anchor_bottom = ratio
	center.anchor_left = 0.5
	center.anchor_right = 0.5
	center.offset_left = -width * 0.5
	center.offset_right = width * 0.5
	center.offset_top = offset_y
	center.offset_bottom = offset_y
	center.grow_vertical = Control.GROW_DIRECTION_BOTH
	center.add_child(node)
	return center


func _create_hud() -> void:
	_grid = Plate.new("grid", skin.u)
	_dot = Plate.new("reticle", skin.u)
	for p in [_grid, _dot]:
		_canvas.add_child(p)
		p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hint = skin.hbox(8)
	var keycap := skin.panel(skin.box(Ink.TEXT, 7, 10, 4, Ink.INVISIBLE, true))
	_key = skin.label("", 15, Ink.INK, true)
	keycap.add_child(_key)
	_hint.add_child(keycap)
	var body := skin.panel(skin.box(Color(Ink.INK, 0.88), 7, 13, 4, Ink.RULE))
	_action = skin.label("", 15, Ink.TEXT)
	body.add_child(_action)
	_hint.add_child(body)
	_hint_mount = _add_center(_hint, 0.74, ui_size.x)


func _update_hud() -> void:
	if not is_instance_valid(_dot):
		return
	var roaming := mode.is_empty()
	var hud := bool(get_setting("hud", true))
	_grid.visible = mode in ["", "debug"] and bool(get_setting("grid", false))
	_dot.visible = roaming and hud
	_dot.active = not _prompt_key.is_empty()
	_dot.queue_redraw()
	_hint.visible = roaming and hud and bool(get_setting("prompts", true)) and not _prompt_key.is_empty()
	if _hint.visible:
		# Leave all floor buttons, the door switches and the alarm label clear.
		var ratio := 0.86 if _prompt_key in LIFT_PROMPTS else 0.74
		_hint_mount.anchor_top = ratio
		_hint_mount.anchor_bottom = ratio
		var bindings: Dictionary = get_setting("bindings", {})
		_key.text = "◎" if host and "controls" in host and host.controls.touch else str(bindings.get("interact", "E"))
		_action.text = tr(_prompt_key).format(_prompt_args)


func _create_notice() -> void:
	_notice = skin.panel(skin.box(Color(Ink.INK, 0.95), 11, 16, 10, Ink.RULE, true))
	var row := skin.hbox(10)
	row.add_child(skin.glyph("star", Ink.GOLD, 15))
	_message = skin.label("", 14, Ink.TEXT, false, true)
	row.add_child(_message)
	_notice.add_child(row)
	_add_center(_notice, 0.085, ui_size.x)


func _update_notice() -> void:
	if not is_instance_valid(_notice):
		return
	_notice.visible = _notice_time > 0.0 and (mode != "" or bool(get_setting("hud", true)))
	if _notice.visible:
		_message.text = tr(_notice_key).format(_notice_args)
		var span := skin.text_font.get_string_size(_message.text, HORIZONTAL_ALIGNMENT_LEFT, -1, skin.px(14)).x
		_message.custom_minimum_size.x = minf(ui_size.x * 0.63, ceilf(span) + skin.px(4))
		_notice.modulate.a = clampf(_notice_time * 5.0, 0.0, 1.0)


func _create_loading() -> void:
	# Fade the composited artwork as a single layer. Its opaque buildings, trees
	# and lights should never reveal hidden overlaps while the scene changes.
	_load_group = CanvasGroup.new()
	_load_group.fit_margin = 0
	_load_group.clear_margin = 0
	_canvas.add_child(_load_group)
	var surface := Control.new()
	surface.size = ui_size
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_load_group.add_child(surface)
	_load = Plate.new("load", skin.u)
	_load.school = _load_school
	_load.mouse_filter = Control.MOUSE_FILTER_STOP
	surface.add_child(_load)
	_load.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var mark := skin.hbox(8)
	mark.position = Vector2(skin.px(34), skin.px(28))
	mark.add_child(skin.glyph("mark", Ink.MINT, 27))
	mark.add_child(skin.label(tr("APP_TITLE"), 17, Ink.TEXT, true))
	surface.add_child(mark)
	var u := minf(ui_size.y / 760.0, ui_size.x / 1260.0)
	var title := skin.vbox(5)
	var next := skin.label(tr("LOAD_TITLE"), 15, Ink.accent(_load_school), true)
	var name_label := skin.label(tr("SCHOOL_" + _load_school), 33, Ink.TEXT, true)
	next.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_child(next)
	title.add_child(name_label)
	_add_center(title, 0.338, ui_size.x, 0, surface)
	var foot := skin.hbox(8)
	foot.custom_minimum_size.x = 484 * u
	foot.add_child(skin.label(tr("LOAD_PROGRESS"), 14, Ink.SOFT))
	foot.add_child(skin.spacer())
	_load_label = skin.label("", 14, Ink.accent(_load_school), true)
	foot.add_child(_load_label)
	_add_center(foot, 0.855, ui_size.x, 0, surface)
	_update_load()


func _update_load() -> void:
	_load.progress = _progress
	_load_label.text = "%d%%" % roundi(_progress * 100.0)
	if OS.has_feature("web"):
		# Keep the skyline retained. Rebuilding hundreds of vector paths per
		# frame exhausts D3D12 allocations on integrated WebGPU adapters.
		var line:=_load.get_node_or_null("Progress") as ColorRect
		if line==null:
			line=ColorRect.new()
			line.name="Progress"
			line.color=Ink.accent(_load_school)
			_load.add_child(line)
		var unit:=minf(ui_size.y/760.,ui_size.x/1260.)
		line.position=Vector2(ui_size.x*.5-242.*unit,ui_size.y*.891)
		line.size=Vector2(484.*unit*_progress,3.*unit)
		return
	_load.queue_redraw()


func _process(delta: float) -> void:
	if not _ready_for_ui:
		return
	if _notice_time > 0.0:
		_notice_time -= delta
		if _notice_time <= 0.2:
			_update_notice()
	_poll += delta
	if _poll >= 0.24:
		_poll = 0.0
		if is_instance_valid(deck) and not _queued:
			deck.poll()


func _unhandled_key_input(event: InputEvent) -> void:
	if not _ready_for_ui or mode != "debug" or not is_instance_valid(deck) or is_instance_valid(deck._dialog):
		return
	if event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed and event.keycode == KEY_F:
		deck.search()
		get_viewport().set_input_as_handled()
