extends Node
## Exercise the production input path. No synthetic Alt release between blur and refocus.
var host
var failures:=0
var checks:=0

func check(label:String,ok:bool)->void:
	checks+=1
	print("FOCUS_CHECK ",label," ",ok,"  captured=",Input.mouse_mode==Input.MOUSE_MODE_CAPTURED,
		" cursor_free=",host.atlas.cursor_free," play=",host.player.input_enabled)
	if not ok:failures+=1

func frames(count:int)->void:
	for i in count:await get_tree().process_frame

func alt(down:bool,repeat:=false)->void:
	var key:=InputEventKey.new()
	key.keycode=KEY_ALT
	key.pressed=down
	key.echo=repeat
	get_viewport().push_input(key,true)

func turns()->bool:
	var yaw:float=host.player.rotation.y
	var motion:=InputEventMouseMotion.new()
	motion.relative=Vector2(34,0)
	motion.screen_relative=motion.relative
	get_viewport().push_input(motion,true)
	return absf(host.player.rotation.y-yaw)>.001

func captured()->bool:
	return Input.mouse_mode==Input.MOUSE_MODE_CAPTURED and not host.atlas.cursor_free

func cycle(away_frames:int)->void:
	host.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await frames(away_frames)
	check("background",not host.player.input_enabled and not turns())
	host.notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	await frames(2)

func start(game:Node)->void:
	host=game
	await host.manager.finished
	await frames(12)
	check("initial",captured() and turns())
	alt(true)
	check("Alt frees pointer",host.atlas.cursor_free and not turns())
	alt(false)
	check("Alt release",captured() and turns())
	for count in [3,0]:
		alt(true)
		await cycle(count)
		check("Alt+Tab missing key-up "+str(count),captured() and turns())
		alt(true,true)
		check("ignore stale repeat",captured() and turns())
		alt(false)
	await cycle(2)
	check("ordinary focus",captured() and turns())
	host.atlas.toggle(true)
	await cycle(1)
	check("map",host.atlas.opened and not turns() and Input.mouse_mode==Input.MOUSE_MODE_VISIBLE)
	host.atlas.toggle(false)
	check("map closed",captured() and turns())
	host.overlay.toggle_pause()
	await cycle(1)
	check("pause",host.overlay.mode=="pause" and Input.mouse_mode==Input.MOUSE_MODE_VISIBLE and not turns())
	host.overlay.close()
	check("resume",captured() and turns())
	var motion=host.manager.current.motion
	motion.grip="unfinished"
	alt(true)
	host.notification(NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	host.notification(NOTIFICATION_WM_WINDOW_FOCUS_IN)
	check("rapid window switch cancels drag",motion.grip.is_empty() and captured() and turns())
	motion.grip=""
	alt(false)
	host.set_value("free_camera",true)
	await cycle(1)
	check("photo",host.photo.controlling and captured() and not host.player.input_enabled)
	host.set_value("free_camera",false)
	check("leave photo",captured() and turns())
	if "--external-focus" in OS.get_cmdline_user_args():
		await external_focus()
	print("FOCUS_FINISHED checks=",checks," failures=",failures)
	get_tree().quit(1 if failures else 0)

func external_focus()->void:
	# Launch only our own disposable test window. Let the OS send both focus events.
	var tool:=ProjectSettings.globalize_path("res://tools/validation/focus_window.py")
	var python:=OS.get_environment("FOCUS_TEST_PYTHON")
	if python.is_empty():python="python"
	for fullscreen in [false,true]:
		host.set_value("fullscreen",fullscreen)
		await frames(10)
		var label:="fullscreen" if fullscreen else "windowed"
		check(label+" initial focus",get_window().has_focus() and captured())
		alt(true)
		var pid:=OS.create_process(python,["-B",tool])
		if pid<0:
			check(label+" helper",false)
			return
		var start_time:=Time.get_ticks_msec()
		var lost:=false
		while Time.get_ticks_msec()-start_time<6000:
			await get_tree().process_frame
			if not get_window().has_focus() and not host.focusing and not host.player.input_enabled:lost=true
			if lost and get_window().has_focus() and host.focusing:break
		check(label+" OS blur",lost)
		await frames(3)
		check(label+" OS return and yaw",get_window().has_focus() and captured() and turns())
		alt(false)
	host.set_value("fullscreen",false)
