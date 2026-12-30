extends Node
var failures:=0
func check(label:String,ok:bool)->void:
	print("CHECK ",label," ",ok)
	if not ok:failures+=1
func frames(n:int)->void:
	for i in n:await get_tree().process_frame
func start(host:Node)->void:
	await host.manager.finished
	await frames(12)
	var c:Node=host.controls
	var p:Vector2=c.hud.home
	var scale:=get_viewport().get_screen_transform()
	for down in [true,false]:
		var mouse:=InputEventMouseButton.new()
		mouse.button_index=MOUSE_BUTTON_LEFT
		mouse.pressed=down
		mouse.button_mask=MOUSE_BUTTON_MASK_LEFT if down else 0
		mouse.position=scale*p
		mouse.global_position=mouse.position
		Input.parse_input_event(mouse)
		await frames(3)
		check("mouse simulation "+str(down),c.held("move")==down)
	c.begin(2,p)
	c.drag(2,p-Vector2(0,114))
	host.notification(NOTIFICATION_APPLICATION_PAUSED)
	check("pause",not host.player.input_enabled and c.fingers.is_empty())
	host.notification(NOTIFICATION_APPLICATION_RESUMED)
	check("resume",host.player.input_enabled)
	host.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	await frames(5)
	check("back menu",host.overlay.mode=="pause")
	host.overlay.close()
	await frames(3)
	host.avatar.command("vrm_open")
	await frames(6)
	check("picker",host.avatar.picking and not host.player.input_enabled)
	host.avatar.picker.hide()
	host.avatar.picker.canceled.emit()
	await frames(5)
	check("cancel picker",not host.avatar.picking and host.player.input_enabled)
	c.editing=true
	var pos:Vector2=c.hud.points.jump
	c.begin(2,pos)
	c.drag(2,pos-Vector2(33,35))
	c.finish(2,false)
	c.begin(3,c.hud.points.options)
	c.finish(3,false)
	c.resize()
	check("layout",not c.editing and c.hud.points.jump.distance_to(pos-Vector2(33,35))<.1)
	print("DONE ",failures)
	get_tree().quit(failures)
