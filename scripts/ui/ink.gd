extends RefCounted
## Shared scales, fallback families, linework and high-contrast focus states.

const Glyph = preload("res://scripts/ui/emblem.gd")
const LATIN = preload("res://assets/fonts/Manrope-600.ttf")
const DISPLAY = preload("res://assets/fonts/Manrope-800.ttf")
const SC = preload("res://assets/fonts/NotoSansSC-500.ttf")
const JP = preload("res://assets/fonts/NotoSansJP-580.ttf")
const KR = preload("res://assets/fonts/NotoSansKR-500.ttf")

const INK := Color("10182b")
const GLASS := Color("182640")
const INSET := Color("0a1222")
const TEXT := Color("f4f7ff")
const SOFT := Color("afc1d9")
const MUTED := Color("899ebb")
const MINT := Color("67e4cb")
const GOLD := Color("ffd784")
const ROSE := Color("ff92b7")
const BLUE := Color("87bbfb")
const ALERT := Color("ff9f9f")
const RULE := Color("809abb38")
const INVISIBLE := Color(0, 0, 0, 0)
const SCHOOLS := ["HANASAKIGAWA", "HANEOKA", "TSUKINOMORI"]
const WEATHER_ICONS := ["lighting", "cloudy", "weather", "drizzle", "rain", "shower", "after", "fog", "cloudy", "drizzle", "shower", "shower", "fog"]
const LANGUAGE_NAMES := {"zh_CN": "简体中文", "ja": "日本語", "en": "English", "ko": "한국어"}

var u: float
var text_font: FontVariation
var title_font: FontVariation
var theme: Theme

func _init(locale: String, scale: float) -> void:
	u = scale
	var asian: Array[Font] = [SC, JP, KR]
	if locale == "ja":
		asian.assign([JP, SC, KR])
	elif locale == "ko":
		asian.assign([KR, SC, JP])
	text_font = FontVariation.new()
	text_font.base_font = LATIN
	text_font.fallbacks = asian
	title_font = FontVariation.new()
	title_font.base_font = DISPLAY
	title_font.fallbacks = asian
	theme = Theme.new()
	theme.default_font = text_font
	theme.default_font_size = px(15)
	theme.default_base_scale = u
	for node_type in ["Label", "Button", "LineEdit", "PopupMenu", "OptionButton", "TooltipLabel"]:
		theme.set_color("font_color", node_type, TEXT)
		theme.set_color("font_focus_color", node_type, TEXT)
		theme.set_color("font_hover_color", node_type, TEXT)
		theme.set_color("font_pressed_color", node_type, MINT)
		theme.set_color("font_disabled_color", node_type, MUTED)
		theme.set_color("font_selected_color", node_type, TEXT)
		theme.set_color("font_hover_pressed_color", node_type, MINT)
	theme.set_stylebox("panel", "TooltipPanel", box(INK, 7, 10, 6, RULE))
	theme.set_font_size("font_size", "TooltipLabel", px(13))
	theme.set_stylebox("normal", "LineEdit", box(Color(INSET, 0.78), 7, 10, 6, RULE))
	theme.set_stylebox("focus", "LineEdit", box(INVISIBLE, 7, 10, 6, Color(MINT, 0.72)))
	theme.set_color("font_placeholder_color", "LineEdit", MUTED)
	theme.set_color("selection_color", "LineEdit", Color(MINT, 0.3))
	theme.set_color("caret_color", "LineEdit", MINT)
	theme.set_constant("minimum_character_width", "LineEdit", 1)
	theme.set_font_size("font_size", "LineEdit", px(14))
	theme.set_stylebox("panel", "PopupMenu", box(INK, 10, 6, 7, RULE))
	theme.set_stylebox("hover", "PopupMenu", box(Color(MINT, 0.18), 6))
	theme.set_constant("v_separation", "PopupMenu", px(12))
	theme.set_constant("item_start_padding", "PopupMenu", px(8))
	theme.set_constant("item_end_padding", "PopupMenu", px(8))
	theme.set_font_size("font_size", "PopupMenu", px(14))
	theme.set_font("font", "PopupMenu", text_font)
	theme.set_color("font_hover_color", "PopupMenu", MINT)
	theme.set_stylebox("normal", "OptionButton", box(Color(GLASS.lightened(0.07), 0.76), 7, 11, 5, RULE))
	theme.set_stylebox("hover", "OptionButton", box(Color(MINT, 0.15), 7, 11, 5, Color(MINT, 0.4)))
	theme.set_stylebox("pressed", "OptionButton", box(Color(MINT, 0.16), 7, 11, 5, Color(MINT, 0.55)))
	theme.set_stylebox("focus", "OptionButton", box(INVISIBLE, 7, 11, 5, Color(MINT, 0.4)))
	theme.set_stylebox("scroll", "VScrollBar", box(INVISIBLE, 3, 3))
	theme.set_stylebox("grabber", "VScrollBar", box(Color(SOFT, 0.28), 3, 2.5, 10))
	theme.set_stylebox("grabber_highlight", "VScrollBar", box(Color(MINT, 0.75), 3, 3, 10))
	theme.set_stylebox("grabber_pressed", "VScrollBar", box(Color(MINT, 0.9), 3, 3, 10))
	theme.set_stylebox("slider", "HSlider", box(Color("415574"), 4, 0, 2.2))
	theme.set_stylebox("grabber_area", "HSlider", box(MINT, 4, 0, 2.2))
	theme.set_stylebox("grabber_area_highlight", "HSlider", box(MINT.lightened(0.1), 4, 0, 2.2))
	theme.set_stylebox("focus", "HSlider", box(INVISIBLE, 6, 0, 0, Color(MINT, 0.5)))
	theme.set_icon("grabber", "HSlider", _thumb(MINT))
	theme.set_icon("grabber_highlight", "HSlider", _thumb(TEXT))
	theme.set_icon("grabber_disabled", "HSlider", _thumb(SOFT))


func px(n: float) -> int:
	return roundi(n * u)


func _thumb(color: Color) -> Texture2D:
	var d := px(16)
	var im := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var center := Vector2.ONE * 0.5 * d
	for x in d:
		for y in d:
			var dist := center.distance_to(Vector2(x + 0.5, y + 0.5))
			var c := INK.lerp(color, clampf(d * 0.38 - dist, 0, 1))
			c.a = clampf(d * 0.5 - dist, 0, 1)
			im.set_pixel(x, y, c)
	return ImageTexture.create_from_image(im)


static func accent(id: String) -> Color:
	return MINT if id == SCHOOLS[0] else (ROSE if id == SCHOOLS[1] else GOLD)


static func time_text(hour: float) -> String:
	var t := posmod(roundi(hour * 60.0), 24 * 60)
	return "%02d:%02d" % [floori(t / 60.0), t % 60]


func box(color: Color, radius: int = 0, mx: float = 0, my: float = 0, border := INVISIBLE, shadow := false) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = color
	b.set_corner_radius_all(px(radius))
	b.corner_detail = 12
	b.anti_aliasing = true
	b.content_margin_left = px(mx)
	b.content_margin_right = px(mx)
	b.content_margin_top = px(my)
	b.content_margin_bottom = px(my)
	if border.a > 0:
		b.border_color = border
		b.set_border_width_all(maxi(1, px(1)))
	if shadow:
		b.shadow_color = Color("03081770")
		b.shadow_offset = Vector2(0, px(5))
		b.shadow_size = px(22)
	return b


func glyph(id: String, color := TEXT, dim := 20.0) -> Control:
	return Glyph.new(id, color, px(dim))


func label(value: String, size := 15.0, color := TEXT, bold := false, should_wrap := false) -> Label:
	var node := Label.new()
	node.text = value
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	node.add_theme_font_size_override("font_size", px(size))
	node.add_theme_color_override("font_color", color)
	if bold:
		node.add_theme_font_override("font", title_font)
	if should_wrap:
		node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return node


func pill(value: String, bg := Color(MINT, 0.13), fg := MINT, size := 12.0) -> PanelContainer:
	var p := panel(box(bg, 6, 8, 3))
	var t := label(value, size, fg, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(t)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return p


func panel(style: StyleBox) -> PanelContainer:
	var node := PanelContainer.new()
	node.add_theme_stylebox_override("panel", style)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return node


func margins(left: float, top: float, right: float, bottom: float) -> MarginContainer:
	var m := MarginContainer.new()
	var values := [left, top, right, bottom]
	var edges := ["left", "top", "right", "bottom"]
	for i in values.size():
		m.add_theme_constant_override("margin_" + edges[i], px(values[i]))
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return m


func hbox(gap := 8.0, grow := false) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", px(gap))
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if grow:
		h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return h


func vbox(gap := 8.0, grow := false) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", px(gap))
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if grow:
		v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return v


func spacer(grow := true, x := 0.0, y := 0.0) -> Control:
	var n := Control.new()
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	n.custom_minimum_size = Vector2(px(x), px(y))
	if grow:
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return n


func rule(vertical := false) -> ColorRect:
	var n := ColorRect.new()
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	n.color = RULE
	n.custom_minimum_size = Vector2(maxi(1, px(1)), maxi(1, px(1)))
	if vertical:
		n.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return n


func scroll() -> ScrollContainer:
	var s := ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.follow_focus = true
	return s


func button(title: String, action: Callable, style := "normal", height := 36.0, size := 14.0, icon := "", trailing := "") -> Button:
	var b := Button.new()
	var fg := TEXT
	var bg := Color(SOFT, 0.085)
	var edge := RULE
	var hover := Color(SOFT, 0.16)
	var hover_fg := MINT
	var lead_color := SOFT
	var inset := 11.0
	match style:
		"primary":
			fg = INK
			lead_color = INK
			bg = MINT
			hover = MINT.lightened(0.22)
			edge = INVISIBLE
			hover_fg = INK
		"selected":
			fg = MINT
			lead_color = MINT
			bg = Color(MINT, 0.14)
			edge = Color(MINT, 0.25)
			hover = Color(MINT, 0.2)
		"ghost", "menu", "tab":
			edge = INVISIBLE
			bg = INVISIBLE
			hover = Color(SOFT, 0.12)
			if style == "tab":
				fg = SOFT
		"danger":
			fg = ALERT
			lead_color = ALERT
			hover_fg = ALERT.lightened(0.16)
			bg = Color(ALERT, 0.08)
			hover = Color(ALERT, 0.17)
			edge = INVISIBLE
		"icon":
			inset = 0.0
			fg = SOFT
			edge = INVISIBLE
			bg = INVISIBLE
		"fold":
			inset = 0.0
			fg = SOFT
			edge = INVISIBLE
			bg = INVISIBLE
			hover = INVISIBLE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_stylebox_override("normal", box(bg, 9, inset, 1, edge))
	b.add_theme_stylebox_override("hover", box(hover, 9, inset, 1, edge))
	b.add_theme_stylebox_override("pressed", box(hover.lightened(0.08), 9, inset, 1, edge))
	b.add_theme_stylebox_override("focus", box(INVISIBLE, 9, inset, 1, Color(MINT, 0.65)))
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_focus_color", fg)
	b.add_theme_color_override("font_hover_color", hover_fg)
	b.add_theme_color_override("font_pressed_color", hover_fg)
	b.add_theme_font_size_override("font_size", px(size))
	b.custom_minimum_size = Vector2(0, px(height))
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if action.is_valid():
		b.pressed.connect(action)
	if icon.is_empty() and trailing.is_empty():
		b.text = title
		if style in ["primary", "selected"]:
			b.add_theme_font_override("font", title_font)
		return b
	# Layout nested content independently of the engine's per-platform button icons.
	var pad := margins(inset, 1, inset, 1)
	b.add_child(pad)
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var h := hbox(9)
	pad.add_child(h)
	if not icon.is_empty():
		h.add_child(glyph(icon, lead_color, 20 if style in ["menu", "primary"] else 17))
	if style == "icon":
		h.alignment = BoxContainer.ALIGNMENT_CENTER
		b.custom_minimum_size.x = px(height)
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		b.tooltip_text = title
	else:
		var text := label(title, size, fg, style in ["primary", "selected"])
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(text)
		b.mouse_entered.connect(func(): text.add_theme_color_override("font_color", hover_fg))
		b.mouse_exited.connect(func(): text.add_theme_color_override("font_color", fg))
		if not trailing.is_empty():
			if trailing.begins_with("@"):
				h.add_child(glyph(trailing.substr(1), lead_color, 17))
			else:
				h.add_child(pill(trailing, Color(fg, 0.085), fg, 11.5))
	b.accessibility_name = title
	return b
