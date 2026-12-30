extends Node
var host:Node
var c:Node
var prefix:String
var errors:=0
func frames(n:int)->void:
	for i in n:await get_tree().process_frame
func check(label:String,ok:bool)->void:
	print("CHECK ",label," ",ok)
	if not ok:errors+=1
func finger(id:int,p:Vector2,state:=1)->void:
	var e:InputEvent
	if state==2:e=InputEventScreenDrag.new()
	else:
		e=InputEventScreenTouch.new()
		e.pressed=state==1
		e.canceled=state==-1
	e.index=id
	e.position=p
	get_viewport().push_input(e,true)
func tap(p:Vector2)->void:
	finger(4,p)
	finger(4,p,0)
func shot(label:String)->void:
	await frames(5)
	await RenderingServer.frame_post_draw
	var img:=get_viewport().get_texture().get_image()
	print("SHOT ",label," ",img.get_size()," ",img.save_png("res://reports/mobile011/"+prefix+"_"+label+".png"))
func start(game:Node)->void:
	host=game
	c=host.controls
	prefix=RenderingServer.get_current_rendering_method()
	await host.manager.finished
	host.set_value("audio_mode",4)
	host.set_value("transition",0.)
	host.set_value("hour",14.)
	host.set_value("weather",0)
	host.atmosphere.force_update()
	await frames(42)
	await shot("gate")
	var timings:=[]
	for j in 90:
		var t:=Time.get_ticks_usec()
		await get_tree().process_frame
		timings.append((Time.get_ticks_usec()-t)*.001)
	timings.sort()
	print("BENCH mean_fps=",1000./timings.reduce(func(sum,x):return sum+x,0.)*timings.size()," median_ms=",timings[45]," p95_ms=",timings[85]," FPS=",Engine.get_frames_per_second()," static_bytes=",OS.get_static_memory_usage()," gpu_bytes=",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)," scale=",get_window().scaling_3d_scale)
	if prefix!="mobile":get_tree().quit();return
	await extra_tests()
	var a:Node=host.player
	var p:Vector2=c.hud.home
	var q:=Vector2(1100,410)
	var yaw:float=a.rotation.y
	finger(1,p)
	finger(3,q)
	finger(1,p+Vector2(15,-40),2)
	var slow:float=c.axis().length()
	finger(1,p+Vector2(45,-140),2)
	finger(3,q+Vector2(120,45),2)
	finger(6,c.hud.points.jump)
	check("simultaneous",slow>0. and slow<.5 and c.running() and yaw!=a.rotation.y and c.jump and c.fingers.size()==3)
	await frames(6)
	finger(6,p,0)
	finger(1,p,-1)
	finger(3,q,0)
	check("cancel",c.axis().is_zero_approx() and not c.running())
	tap(c.hud.points.options)
	await shot("options")
	c.close_panel()
	for size in [Vector2i(960,720),Vector2i(1080,720),Vector2i(1280,640),Vector2i(1300,600),Vector2i(1200,540),Vector2i(1500,500),Vector2i(450,800)]:
		get_window().size=size
		await frames(5)
		var ok:=true
		for key in c.hud.points:ok=ok and c.safe_rect().has_point(c.hud.points[key])
		check(str(get_window().size),ok and get_window().size==size)
	await shot("portrait")
	tap(c.hud.points.debug)
	await shot("debug")
	for pair in [["en","avatar"],["ko","photo"],["ja","rendering"],["zh_CN","school"]]:
		host.set_value("language",pair[0])
		host.overlay.show_debug(pair[1])
		await shot(pair[0]+"_"+pair[1])
		check(pair[0],host.overlay.language==pair[0] and host.overlay.deck._main.size.x<=host.overlay.ui_size.x)
	host.overlay.close()
	get_window().size=Vector2i(1280,720)
	await frames(5)
	var m:Node=host.manager.current.motion
	await flight(Vector3(4.1725,0.,-24.65),Vector3(4.1725,1.8,-20.26))
	m.set_target("curtain/M2-360.Drape~003",0.,true,false)
	m.set_target("window/M2-Hall.Sash~035",0.,true,false)
	await m.campus.seats.command("seat_window")
	await frames(20)
	tap(c.hud.points.interact)
	await frames(135)
	check("sit",m.campus.seats.state=="Seated")
	print("SEAT ",m.campus.seats.state)
	await slide_test(Vector3(-12.08,5.13,-18.854),"curtain/M2-360.Drape~003")
	await shot("curtain")
	m.set_target("curtain/M2-360.Drape~003",1.,true,false)
	await slide_test(Vector3(-11.32,5.15,-18.63),"window/M2-Hall.Sash~035")
	if a.seating:tap(c.hud.points.rise)
	await frames(135)
	check("rise",not a.seating)
	await avatar_test(a)

func slide_test(point:Vector3,id:String)->void:
	var a:Node=host.player
	var m:Node=host.manager.current.motion
	var dir:Vector3=a.camera.global_position.direction_to(point)
	a.rotation.y=atan2(-dir.x,-dir.z)
	a.view_pitch.rotation.x=asin(dir.y)
	await frames(14)
	var center:=get_viewport().get_visible_rect().get_center()
	var h:Dictionary=m.pick(center)
	print("PICK ",h)
	finger(9,center)
	await get_tree().create_timer(.38).timeout
	finger(9,center+Vector2(180,0),2)
	finger(9,center,0)
	await frames(50)
	print("SLIDE ",id," ",m.groups[id].value)
	check(id,h.get("id","")==id and absf(m.groups[id].value-.6)<.02)

func avatar_test(a:Node)->void:
	var p:Vector2=c.hud.home
	var q:=Vector2(1100,410)
	var yaw:float
	var loaded:bool=host.avatar.load_avatar(ProjectSettings.globalize_path("res://.work/motion015/cc/HairSample_Female.vrm"))
	check("vrm",loaded)
	if loaded:
		tap(c.hud.points.perspective)
		await frames(20)
		var before:float=host.settings.orbit_distance
		finger(2,q)
		finger(5,q+Vector2(150,0))
		finger(2,q-Vector2(100,0),2)
		finger(5,q,0)
		yaw=a.rotation.y
		finger(2,q-Vector2(101,0),2)
		check("pinch",host.settings.orbit_distance<before and absf(a.rotation.y-yaw)<.01)
		finger(2,q,0)
		await shot("vrm")
		tap(c.hud.points.perspective)
	tap(c.hud.points.photo)
	await frames(6)
	check("photo",host.photo.enabled)
	await host.photo.take(false,"res://reports/mobile011/camera.png")
	check("capture",FileAccess.file_exists("res://reports/mobile011/camera.png"))
	tap(c.hud.points.photo)
	check("bytes",host.avatar.import_bytes(FileAccess.get_file_as_bytes("res://.work/motion015/cc/HairSample_Female.vrm")))
	host.set_value("third_person",false)
	for school in ["haneoka","tsukinomori"]:
		host.manager.request(school)
		await host.manager.finished
		host.set_value("weather",10)
		await frames(25)
		p=c.hud.home
		finger(1,p)
		finger(1,p+Vector2(0,-98),2)
		await frames(18)
		print("WALK ",school," ",a.velocity)
		finger(1,p,0)
		await shot(school)
		if school=="haneoka":await switch_test()
		else:await flight(Vector3(-26.86,.30,-4.71),Vector3(-22.25,2.4,-5.55))
	host.avatar.remove()
	await frames(12)
	print("DONE ",errors)
	get_tree().quit(errors)

func flight(start_at:Vector3,end:Vector3)->void:
	var a:Node=host.player
	var feet=a.standing_point(start_at,.46,.68)
	check("stair start",feet!=null)
	if feet==null:return
	var d:Vector3=(end-start_at)*Vector3(1,0,1)
	a.warp(feet,atan2(-d.x,-d.z),.06)
	await frames(12)
	var p:Vector2=c.hud.home
	finger(1,p)
	finger(1,p+Vector2(0,-101),2)
	for i in 218:
		if (end-a.position).dot(d.normalized())<.16:break
		await get_tree().physics_frame
	finger(1,p,0)
	await frames(20)
	print("STAIR ",a.position," miss ",a.position.distance_to(end))
	check("stairs",a.position.distance_to(end)<.34)

func switch_test()->void:
	var a:Node=host.player
	var m:Node=host.manager.current.motion
	for key in m.groups:
		var g:Dictionary=m.groups[key]
		if g.kind!="light" or g.parts[0].local[0][2]!="pick":continue
		var xf:Transform3D=g.parts[0].origin
		var pt:Vector3=xf*g.parts[0].local[0][0].origin
		var feet=a.standing_point(pt+xf.basis.z*.95-Vector3.UP*1.25,.68,.8)
		if feet==null:continue
		var dir:Vector3=(feet+Vector3.UP*host.settings.eye_height).direction_to(pt)
		a.warp(feet,atan2(-dir.x,-dir.z),asin(dir.y))
		await frames(5)
		var pos:Vector2=a.camera.unproject_position(pt)
		if m.pick(pos).get("id","")!=key:continue
		var before:bool=host.atmosphere.get_light_state(g.group)
		var p:Vector2=c.hud.home
		finger(1,p)
		finger(1,p+Vector2(10,-45),2)
		finger(2,Vector2(1120,380))
		finger(2,Vector2(1140,380),2)
		finger(3,c.hud.points.interact)
		await frames(6)
		print("SWITCH ",key," ",before," ",host.atmosphere.get_light_state(g.group))
		check("move turn switch",before!=host.atmosphere.get_light_state(g.group))
		check("compact grid",host.atmosphere.lamps.grid.get_size()==Vector2(1536,2880))
		c.clear()
		await shot("switch")
		return
	check("switch found",false)

func extra_tests()->void:
	var p:Vector2=c.hud.home
	host.set_value("stick_float",false)
	finger(9,p+Vector2(6,-1))
	check("dead zone",c.axis().is_zero_approx())
	finger(9,p+Vector2(31,-65),2)
	tap(c.hud.points.sprint)
	check("fixed and locked",c.running() and c.axis().x>0. and c.axis().y<0.)
	host.notification(NOTIFICATION_APPLICATION_PAUSED)
	check("background",c.fingers.is_empty() and not c.running())
	host.notification(NOTIFICATION_APPLICATION_RESUMED)
	host.set_value("stick_float",true)
	var pseudo:=InputEventMouseMotion.new()
	pseudo.device=InputEvent.DEVICE_ID_EMULATION
	check("emulated mouse suppressed",c.route(pseudo))
	for i in 5:
		c.profile(i)
		await frames(3)
		check("tier "+str(i),host.settings.mobile_profile==i and Engine.max_fps==[30,45,60,90,90][i])
	c.profile(1)
	c.pressure()
	check("pressure",host.display.throttled and get_window().scaling_3d_scale<.62)
	c.pressure_time=0.
	c.budget(false)
	get_window().scaling_3d_scale=host.settings.render_scale
	host.set_value("touch_left",true)
	c.resize()
	check("mirror",c.hud.home.x>c.safe_rect().get_center().x)
	host.set_value("touch_left",false)
	c.resize()
	tap(c.hud.points.school)
	await frames(4)
	check("school panel",host.overlay.page=="school")
	host.overlay.close()
	await frames(3)
	tap(c.hud.points.options)
	await frames(4)
	var close:Button=c.panel.box.get_child(0).get_child(0).get_child(1)
	var center:=close.get_global_rect().get_center()
	var device:=get_viewport().get_screen_transform()*center
	for down in [true,false]:
		var ev:=InputEventScreenTouch.new()
		ev.position=device
		ev.index=0
		ev.pressed=down
		Input.parse_input_event(ev)
		await frames(3)
	check("menu native touch",c.panel==null)
	if c.panel:c.close_panel()
	await frames(5)
