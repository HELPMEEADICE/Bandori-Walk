extends ColorRect
const Ink=preload("res://scripts/ui/ink.gd")
var manager:Node
var box:PanelContainer
var rows:VBoxContainer
var skin:Ink
var u:=1.

func setup(input:Node)->void:
	manager=input
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color=Color(Ink.INK,.98)
	fit()

func fit()->void:
	if box:
		remove_child(box)
		box.queue_free()
	var rect:Rect2=manager.safe_rect()
	u=minf(rect.size.x/505.,rect.size.y/427.)
	skin=Ink.new(manager.cfg.language,u)
	theme=skin.theme
	box=skin.panel(skin.box(Ink.GLASS,18,18,12,Ink.RULE))
	add_child(box)
	box.size=Vector2(minf(560.*u,rect.size.x),minf(790.*u,rect.size.y))
	box.position=rect.get_center()-box.size*.5
	var column:=VBoxContainer.new()
	box.add_child(column)
	var top:=HBoxContainer.new()
	column.add_child(top)
	var title:=skin.label(tr("TOUCH_TITLE"),20,Ink.MINT,true)
	title.size_flags_horizontal=SIZE_EXPAND_FILL
	top.add_child(title)
	button(top,"MENU_CLOSE",manager.close_panel)
	var scroll:=ScrollContainer.new()
	scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical=SIZE_EXPAND_FILL
	column.add_child(scroll)
	rows=skin.vbox(6)
	rows.size_flags_horizontal=SIZE_EXPAND_FILL
	scroll.add_child(rows)
	button(rows,"TOUCH_EDIT",func():manager.editing=true;manager.close_panel())
	button(rows,"TOUCH_RESET",func():manager.cfg.touch_layout={};manager.hud.arrange())
	for field in ["stick_float","touch_left","touch_gyro","invert_y"]:toggle(field)
	for field in ["stick_dead","stick_radius","stick_gain","stick_curve","touch_x","touch_y","touch_size","touch_alpha"]:slider(field)
	var preset:=OptionButton.new()
	for name_ in ["TOUCH_SAVE","TOUCH_BALANCED","TOUCH_HIGH","TOUCH_ULTRA","QUALITY_5"]:preset.add_item(tr(name_))
	preset.select(manager.cfg.mobile_profile)
	preset.item_selected.connect(func(i):manager.profile(i);fit.call_deferred())
	control("SET_QUALITY",preset)
	var fps:=OptionButton.new()
	var caps:=[30,45,60,90,120]
	if manager.cfg.fps_limit not in caps:caps.append(manager.cfg.fps_limit)
	for value in caps:fps.add_item(str(value))
	fps.select(caps.find(manager.cfg.fps_limit))
	fps.item_selected.connect(func(i):
		manager.host.set_value("fps_limit",caps[i])
		manager.host.set_value("target_fps",maxi(30,caps[i]))
		manager.cfg.mobile_profile=4
		preset.select(4))
	control("SET_FPS_LIMIT",fps)
	toggle("dynamic_scale")
	toggle("left_shoulder")
	for page in ["photo","avatar","rendering"]:
		button(rows,"DEBUG_"+page.to_upper(),func():manager.close_panel();manager.host.overlay.show_debug(page))

func button(parent:Control,key:String,action:Callable)->void:
	var b:=Button.new()
	b.text=tr(key)
	b.custom_minimum_size=Vector2(85,46)*u
	b.pressed.connect(action)
	parent.add_child(b)

func control(label:String,item:Control)->void:
	var line:=HBoxContainer.new()
	rows.add_child(line)
	var caption:=skin.label(tr(label),16,Ink.TEXT)
	caption.size_flags_horizontal=SIZE_EXPAND_FILL
	line.add_child(caption)
	item.custom_minimum_size=Vector2(163,46)*u
	line.add_child(item)

func toggle(field:String)->void:
	var b:=CheckButton.new()
	b.button_pressed=manager.cfg[field]
	b.toggled.connect(func(v):
		manager.host.set_value(field,v)
		if field=="dynamic_scale":manager.cfg.mobile_profile=4
		manager.hud.arrange())
	control("SET_"+field.to_upper(),b)

func slider(field:String)->void:
	var limits:Array=manager.host.Preferences.RANGES[field]
	var s:=HSlider.new()
	s.min_value=limits[0]
	s.max_value=limits[1]
	s.step=1. if field=="stick_radius" else .01
	s.value=manager.cfg[field]
	var value:=skin.label("%.2f"%s.value,14,Ink.MINT)
	s.value_changed.connect(func(v):
		value.text="%.2f"%v
		manager.host.set_value(field,v)
		manager.hud.arrange())
	control("SET_"+field.to_upper(),s)
	s.get_parent().add_child(value)
