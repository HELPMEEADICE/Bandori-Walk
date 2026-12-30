extends CanvasLayer
const PlatformIO=preload("res://scripts/core/platform_io.gd")
## Own contacts until release. Menu controls receive Godot's single emulated pointer.
const HUD=preload("res://scripts/mobile/pad.gd")
const Options=preload("res://scripts/mobile/options.gd")
var host:Node
var cfg:Dictionary
var touch:=false
var mobile:=false
var hud:=HUD.new()
var panel:Control
var fingers:Dictionary={}
var stick:=Vector2.ZERO
var base:=Vector2.ZERO
var origin:=Vector2.ZERO
var sprint:=false
var locked:=false
var jump:=false
var editing:=false
var spring_interval:=0.
var pressure_time:=0.
var sample_time:=0.
var misses:=0
var pad_id:=-1
var gyro_filter:=Vector2.ZERO

func configure(game:Node)->void:
	host=game
	cfg=game.settings
	mobile=RenderingServer.get_current_rendering_method()=="mobile"
	if "--simulate-touch" in OS.get_cmdline_user_args():Input.emulate_touch_from_mouse=true
	touch=Input.emulate_touch_from_mouse or PlatformIO.touch_available() or "--touch" in OS.get_cmdline_user_args()
	if mobile:profile(cfg.mobile_profile,true)

func profile(index:int,initial:=false)->void:
	cfg.mobile_profile=index
	if index<4:
		host.preferences.set_quality(index)
		cfg.merge({"fsr2":false,"taa":false,"fsr":false,"msaa":[0,0,1,1][index],
			"fxaa":index<2,"render_scale":[.68,.8,.92,1.][index],"dynamic_scale":true,
			"shadow_quality":[0,1,1,2][index],"glow":true,"refraction":[0.,.28,.6,1.][index],
			"reflection_probe":false,"ssao":false,"ssil":false,"ssr":false,"volume":false,"sdfgi":false,
			"fps_limit":[30,45,60,90][index],"target_fps":[30,45,60,90][index]},true)
	if mobile:cfg.reflection_probe=false
	if not initial:
		host.display.apply()
		if host.manager.current:host.manager.current.apply_distance(cfg.view_distance,cfg.vegetation,cfg.occlusion,cfg.lod_bias)
		host.atmosphere.refresh_scene()
		host.preferences.mark()
		budget(false)

func mount()->void:
	layer=84
	add_child(hud)
	hud.setup(self)
	get_viewport().size_changed.connect(resize)
	resize()
	budget(false)

func safe_rect()->Rect2:
	var v:=host.get_viewport().get_visible_rect()
	if DisplayServer.get_name()=="headless":return v
	var r:=DisplayServer.get_display_safe_area()
	if r.has_area() and (OS.has_feature("mobile") or host.get_window().mode!=Window.MODE_WINDOWED):
		var k:=v.size/Vector2(DisplayServer.screen_get_size())
		return Rect2(Vector2(r.position)*k,Vector2(r.size)*k).intersection(v)
	return v

func resize()->void:
	clear()
	hud.arrange()
	if panel:panel.fit()

func budget(low:bool)->void:
	if not mobile:return
	host.display.throttled=low
	if is_instance_valid(host.manager.current) and is_instance_valid(host.manager.current.stream):
		host.manager.current.stream.memory_low=pressure_time>0.
	var tier:int=0 if low else cfg.mobile_profile
	host.atmosphere.rain.density=[.34,.5,.7,.86,.7][tier]
	host.atmosphere.lamps.mobile_limit=[6,9,12,16,12][tier]
	spring_interval=[.032,.024,.016,0.,.016][tier]
	if host.avatar.mm:host.avatar.mm.query_interval=[.21,.17,.133,.133,.133][tier]
	host.get_window().mesh_lod_threshold=1.6/maxf(.1,cfg.lod_bias)*(1.5 if low else 1.)

func pressure()->void:
	pressure_time=15.
	if mobile:
		budget(true)
		if cfg.dynamic_scale:host.get_window().scaling_3d_scale=minf(.61,cfg.render_scale)

func _process(dt:float)->void:
	var live:bool=(host.player.input_enabled or host.photo.controlling) and host.focusing
	hud.visible=touch and live and not panel
	if hud.visible:hud.animate(dt)
	if not live:return
	if mobile:
		sample_time+=dt
		pressure_time=maxf(0.,pressure_time-dt)
		if sample_time>=2.:
			sample_time=0.
			var mem:Dictionary=OS.get_memory_info()
			var free:int=mem.get("available",-1)
			if (free>0 and free<268435456) or PlatformIO.hot():pressure()
			misses=clampi(misses+(1 if host._frame_ms>1190./cfg.target_fps else -1),0,4)
			budget(misses>=2 or pressure_time>0.)
	if pad_id>=0 and pad_id in Input.get_connected_joypads():
		var a:=Vector2(Input.get_joy_axis(pad_id,JOY_AXIS_RIGHT_X),Input.get_joy_axis(pad_id,JOY_AXIS_RIGHT_Y))
		if a.length()>.16:rotate_view(a.normalized()*(a.length()-.16)*dt*1800.)
	if touch and cfg.touch_gyro and not editing and OS.has_feature("mobile"):
		var g:=Input.get_gyroscope()
		gyro_filter=gyro_filter.lerp(Vector2(-g.y,-g.x),1.-exp(-18.*dt))
		if gyro_filter.length()>.023:rotate_view(gyro_filter*minf(.05,dt)*450.)

func rotate_view(d:Vector2)->void:
	var motion:=d*Vector2(cfg.touch_x,cfg.touch_y)
	if host.photo.controlling:host.photo.look(motion)
	else:host.player.look(motion)

func axis()->Vector2:
	return (Input.get_vector("left","right","forward","backward",.14)+stick).limit_length()

func held(key:String)->bool:
	for t in fingers.values():
		if t.role==key:return true
	return false

func consume_jump()->bool:
	var once:=jump
	jump=false
	return once

func vertical()->float:
	return clampf(Input.get_axis("crouch","jump")+float(held("jump"))-float(held("crouch")),-1.,1.)

func running()->bool:return locked or sprint

func clear()->void:
	fingers.clear()
	stick=Vector2.ZERO
	gyro_filter=Vector2.ZERO
	sprint=false
	locked=false
	jump=false

func route(e:InputEvent)->bool:
	if e is InputEventJoypadMotion or e is InputEventJoypadButton:pad_id=e.device
	if panel:
		if e.is_action_pressed("pause"):close_panel()
		return not (e is InputEventMouse or e is InputEventScreenTouch or e is InputEventScreenDrag)
	if e is InputEventMouse:
		if Input.emulate_touch_from_mouse and (host.player.input_enabled or host.photo.controlling):return true
		if e.device==InputEvent.DEVICE_ID_EMULATION:
			return host.player.input_enabled or host.photo.controlling
		if touch and not editing and fingers.is_empty() and e is InputEventMouseMotion and e.relative.length()>2. and not host.overlay.is_open():
			touch=false
			clear()
			host._input_mode()
			return true
		return false
	if not (e is InputEventScreenTouch or e is InputEventScreenDrag):return false
	if not touch:
		touch=true
		host._input_mode()
		host.overlay.refresh()
	if not host.focusing or not (host.player.input_enabled or host.photo.controlling):return false
	if e is InputEventScreenTouch:
		if e.pressed and not e.canceled:begin(e.index,e.position)
		else:finish(e.index,e.canceled)
	elif fingers.has(e.index):drag(e.index,e.position)
	return true

func begin(id:int,p:Vector2)->void:
	if fingers.has(id):finish(id,true)
	var key:=hud.hit(p)
	var t:={"role":key,"p":p,"start":p,"time":Time.get_ticks_msec(),"tap":true}
	fingers[id]=t
	if editing:
		if key=="options":editing=false
		elif key!="":t.role="edit";t.key=key
		else:t.role="ignore"
		return
	if key!="":
		match key:
			"jump":jump=host.player.mode==0 and not host.photo.enabled
			"sprint":locked=not locked
			"rise":
				if host.player.seating:host.player.seating.leave()
			"interact":host.manager.current.motion.request_use()
			"flashlight":host.player.torch.visible=not host.player.torch.visible
			"perspective":host.set_value("third_person",not cfg.third_person)
			"school":host.overlay.show_pause("school")
			"photo":host.set_value("free_camera",not host.photo.enabled)
			"shot":host.photo.take(false)
			"pause":host.overlay.toggle_pause()
			"debug":host.overlay.toggle_debug()
			"options":open_panel()
		return
	var r:=safe_rect()
	var side:float=(p.x-r.position.x)/r.size.x
	if cfg.touch_left:side=1.-side
	if not held("move") and ((cfg.stick_float and side<.44 and p.y>r.position.y+r.size.y*.3) or p.distance_to(hud.home)<hud.radius*1.25):
		t.role="move"
		base=p.clamp(r.position+Vector2.ONE*hud.radius,r.end-Vector2.ONE*hud.radius) if cfg.stick_float else hud.home
		origin=p if cfg.stick_float else base
		if not cfg.stick_float:update_stick(p)
		return
	if held("pinch"):
		t.role="ignore"
		return
	if held("view"):
		for other in fingers.values():
			if other.role=="view":
				other.tap=false
				other.role="pinch"
				other.erase("target")
				t.role="pinch"
				t.tap=false
				return
	t.role="view"
	if not host.photo.enabled:
		var h:Dictionary=host.manager.current.motion.pick(p)
		if "WINDOW" in h.get("key","") or "CURTAIN" in h.get("key",""):t.target=h.id

func update_stick(p:Vector2)->void:
	var d:Vector2=(p-origin)/hud.radius
	var n:=clampf((d.length()-cfg.stick_dead)/(1.-cfg.stick_dead),0.,1.)
	sprint=n>.82
	var speed:=minf(1.,pow(n/.78,cfg.stick_curve)*cfg.stick_gain)
	if sprint and not locked:
		speed=lerpf(speed*cfg.walk_speed/cfg.sprint_speed,1.,smoothstep(.82,1.,n))
	stick=d.normalized()*speed

func drag(id:int,p:Vector2)->void:
	var t:Dictionary=fingers[id]
	var delta:Vector2=p-t.p
	var offset:Vector2=p-t.start
	if offset.length()>13.*hud.unit:t.tap=false
	match t.role:
		"move":update_stick(p)
		"edit":hud.place(t.key,p)
		"pinch":
			for other in fingers.values():
				if other.role=="pinch" and not is_same(other,t) and cfg.third_person:
					host.set_value("orbit_distance",cfg.orbit_distance+(other.p.distance_to(t.p)-other.p.distance_to(p))*.006/hud.unit)
		"view":
			if t.has("target") and t.get("still",true) and not held("grip") and Time.get_ticks_msec()-t.time>=320:
				grasp(t)
			if t.role=="view" and not t.tap:
				t.still=false
				var dpi:=DisplayServer.screen_get_dpi()
				var density:=clampf(float(dpi)*safe_rect().size.y/host.get_window().size.y/300.,.78,1.3) if dpi>0 and OS.has_feature("mobile") else 1.
				rotate_view(delta/hud.unit/density)
	if t.role=="grip":
		var motion:Node=host.manager.current.motion
		var g:Dictionary=motion.groups[t.target]
		if g.center.distance_to(host.player.position+Vector3.UP*1.3)<3.6:
			motion.slide(t.target,clampf(t.value+(offset.x-offset.y)/(300.*hud.unit),0.,1.))
	t.p=p

func grasp(t:Dictionary)->void:
	var m:Node=host.manager.current.motion
	if m.pick(t.start).get("id","")==t.target:
		t.role="grip"
		t.value=m.groups[t.target].value
		t.tap=false

func finish(id:int,cancel:bool)->void:
	if not fingers.has(id):return
	var t:Dictionary=fingers[id]
	fingers.erase(id)
	match t.role:
		"move":
			stick=Vector2.ZERO
			sprint=false
		"pinch":
			for other in fingers.values():
				if other.role=="pinch":other.role="view"
		"view":
			if t.tap and not cancel and not host.photo.enabled and Time.get_ticks_msec()-t.time<320:
				var m:Node=host.manager.current.motion
				var h:Dictionary=m.pick(t.p)
				if not h.is_empty():m.activate(h)
	if cancel:
		if t.role=="jump":jump=false
		if t.role=="sprint":locked=false

func open_panel()->void:
	clear()
	host.overlay.show_pause()
	panel=Options.new()
	add_child(panel)
	panel.setup(self)

func close_panel()->void:
	if not panel:return
	panel.queue_free()
	panel=null
	host.overlay.close()
	host.preferences.mark()
