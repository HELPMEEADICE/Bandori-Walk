extends "res://tools/validation/avatar015.gd"
const DoorTests=preload("res://tools/validation/doors.gd")
const Car=preload("res://scripts/interaction/lift_car.gd")
var capture_id:=0
var filming:=false
var chapters:=[]
var meta:={}
var count:=0

func _capture()->void:
	if not filming:return
	count+=1
	if count%2==0:
		capture_id+=1
		get_viewport().get_texture().get_image().save_jpg("res://.work/motion015/movie/%05d.jpg"%capture_id,.94)

func mark(title:String)->void:
	chapters.append([title,frames,capture_id])
	print("CHAPTER ",title," ",frames," ",capture_id)

func start(game:Node)->void:
	host=game
	a=host.player
	av=host.avatar
	await host.manager.finished
	suite="tour"
	logs=FileAccess.open(OUT+suite+".csv",FileAccess.WRITE)
	logs.store_line("tick,school,stage,x,y,z,speed,frame,clip,cost,search_us,Lslide_mm,Rslide_mm,Lbelow_mm,Rbelow_mm,rotation_deg,touch,arm,grounded,reach,bone")
	host.set_value("hour",15.)
	host.set_value("shutter",.1)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.work/motion015/movie"))
	if "--film" in OS.get_cmdline_user_args():RenderingServer.frame_post_draw.connect(_capture)
	var quick:bool="--quick" in OS.get_cmdline_user_args()
	check(not av.model and not host.settings.third_person,"empty on launch")
	if not read_avatar(SRC+"HairSample_Female_1.vrm"):
		finish()
		return
	if not quick:
		var model:Node=av.model
		check(not av.load_avatar(ProjectSettings.globalize_path(SRC+"missing.vrm")) and av.model==model,"invalid keeps old")
		await menus()
		await segment("settle",30)
		host.overlay._notice_time=0.
		host.overlay._update_notice()
		filming=true
		mark("walk")
		await segment("idle",30)
		await segment("walk",86,Vector3.FORWARD)
		mark("run")
		await segment("sprint",64,Vector3.FORWARD,true)
		await segment("brake",38)
		mark("turn")
		await segment("reverse",65,Vector3.BACK)
		await segment("curve",36,Vector3.RIGHT)
		await segment("jump",58,Vector3.FORWARD,false,true)
		await segment("stop",35)
		mark("crouch")
		a.release_drive()
		key(KEY_C)
		for i in 35:
			current="crouch"
			await get_tree().physics_frame
			observe()
		check(a.volume.height<1.25,"crouch")
		key(KEY_C,false)
		await segment("rise",27)
		key(KEY_Q)
		key(KEY_V)
		mark("view")
		await segment("first",31)
		check(av.blend==0. and not av.model.meshes[0].visible,"first person hides")
		key(KEY_V)
		await segment("third",34)
		check(av.blend==1. and av.shoulder<0.,"switch shoulder")
		key(KEY_Q)
		host.set_value("mm_debug",true)
		mark("diagnostics")
		await segment("trace",50,Vector3.FORWARD)
		await shot("trace")
		await segment("trace",32,Vector3.RIGHT)
		host.set_value("mm_debug",false)
		filming=false
		await flight(Vector3(4.1725,0.,-24.65),Vector3(4.1725,1.8,-20.26))
	await doorway()
	filming=false
	host.manager.request("HANEOKA")
	await host.manager.finished
	check(av.model!=null and host.settings.third_person,"keep on travel")
	if not read_avatar(SRC+"HairSample_Male.vrm"):
		finish()
		return
	await elevator()
	filming=false
	if not quick:
		host.manager.request("TSUKINOMORI")
		await host.manager.finished
		host.set_value("hour",16.25)
		read_avatar(SRC+"HairSample_Female.vrm")
		await flight(Vector3(-26.86,.30,-4.71),Vector3(-22.25,2.4,-5.55))
		await segment("rest",25)
		filming=false
		host.perform("vrm_remove")
		check(not av.model and host.settings.avatar_path=="" and not host.settings.third_person,"unload")
		for i in 28:await get_tree().physics_frame
		await shot("empty")
	meta.chapters=chapters
	meta.images=capture_id
	var f:=FileAccess.open(OUT+"route.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(meta,"  "))
	f.close()
	finish()

func menus()->void:
	key(KEY_DELETE)
	for lang in ["en","ja","ko","zh_CN"]:
		host.set_value("language",lang)
		for page in ["avatar","matching"]:
			host.overlay.show_debug(page)
			for i in 5:await get_tree().process_frame
			check(host.overlay.page==page and host.overlay.language==lang,"page "+lang+page)
			await shot(lang+"_"+page)
	key(KEY_DELETE)

func place(p:Vector3,facing:Vector3,pitch:=0.)->bool:
	var feet=a.standing_point(p,.46,.68)
	check(feet!=null,"invalid start "+str(p))
	if feet==null:return false
	a.warp(feet,atan2(-facing.x,-facing.z),pitch)
	prev_rot.clear()
	locked=[false,false]
	return true

func flight(p:Vector3,end:Vector3)->void:
	var direction:=end-p
	direction.y=0.
	direction=direction.normalized()
	if not place(p,direction,.06):return
	await segment("settle",22)
	mark(host.travel.school+" stairs")
	filming=true
	for i in 221:
		if (end-a.position).dot(direction)<.16:break
		await segment("stairs",1,direction)
		if i==71:await shot(host.travel.school+"_stairs")
	await segment("landing",25)
	var miss:=a.position.distance_to(end)
	meta[host.travel.school+"_miss"]=miss
	check(miss<.34,"stairs "+host.travel.school+" "+str(miss))
	filming=false

func point(p:Vector3,id:String)->bool:
	var cam:Camera3D=a.camera
	var motion:Node=host.manager.current.motion
	for i in 100:
		var v:=p-cam.global_position
		var dir:=-cam.global_basis.z
		var turn:=angle_difference(atan2(-dir.x,-dir.z),atan2(-v.x,-v.z))
		var pitch:=asin(clampf(v.normalized().y,-1.,1.))-asin(clampf(dir.y,-1.,1.))
		a.rotation.y+=clampf(turn*.84,-.10,.10)
		a.view_pitch.rotation.x=clampf(a.view_pitch.rotation.x+clampf(pitch*.84,-.055,.055),-1.25,1.25)
		await segment("aim",1)
		if i>5 and absf(turn)+absf(pitch)<.006 and motion.cast(cam.global_position,-cam.global_basis.z).get("id","")==id:
			key(KEY_E)
			await segment("press",4)
			var ok:bool=av.rig.reach_time>=0.
			print("PRESSED ",id," ",ok," ",av.distance)
			meta[id]=[ok,av.distance]
			return ok
	print("MISS ",id," ",p," ",cam.global_position," ",motion.cast(cam.global_position,-cam.global_basis.z))
	return false

func doorway()->void:
	var tool:=DoorTests.new()
	tool.body=a
	tool.campus=host.manager.current
	tool.motion=tool.campus.motion
	var motion:Node=tool.motion
	for id in motion.groups:
		var g:Dictionary=motion.groups[id]
		if not str(id).begins_with("door/F1.Gym_"):continue
		motion.set_target(id,0.,true,false)
		for i in 3:await get_tree().physics_frame
		var panels:=tool._panels(g,0.)
		if panels.is_empty():continue
		var info:=tool._ray(panels,id,[])
		if info.is_empty():continue
		var pos:Vector3=info.point
		var dir:Vector3=info.aim
		var close:Vector3=info.hit-dir*.54
		close.y=pos.y
		if a.standing_point(close,.34,.54)==null:continue
		if not place(close,dir):continue
		await segment("settle",19)
		filming=true
		mark("door")
		if await point(info.hit,id):
			await segment("open",13)
			await shot("door")
			await segment("open",52)
			check(g.target>.5 and g.value>.5,"door state")
			await segment("passage",52,Vector3(dir.x,0.,dir.z).normalized())
			check(a.position.distance_to(close)>.97,"passage")
			tool.free()
			return
		filming=false
	tool.free()
	check(false,"door not found")

func elevator()->void:
	var school:Node=host.manager.current
	var lifts:Node=school.lifts
	var car:Car=lifts.cars["A"]
	var dir:=Vector3(0.,0.,car.heading)
	var hall:=""
	for spec in school.data.lifts.buttons:
		if spec.kind=="up" and int(spec.floor)==1 and "A" in spec.cars:
			hall=spec.id
			break
	var target:StaticBody3D=lifts.panels.buttons[hall].body
	var start_pos:=car.portal(1)-dir*.56
	start_pos.x=lerpf(start_pos.x,target.global_position.x,.84)
	if not place(start_pos,dir):return
	await segment("settle",25)
	mark("call")
	filming=true
	if not await point(target.global_position,hall):
		check(false,"call")
		return
	await segment("call",16)
	await shot("call")
	for i in 310:
		if car.state==Car.State.DOOR_OPEN:break
		await segment("await",1)
	check(car.state==Car.State.DOOR_OPEN,"doors open")
	mark("enter")
	for i in 54:
		if absf(a.position.x-car.portal(1).x)<.13:break
		await segment("align",1,Vector3.RIGHT*signf(car.portal(1).x-a.position.x))
	await segment("align",14)
	for i in 160:
		if car.local_at_car(a.position).z>=.80:break
		await segment("enter",1,dir)
	await segment("inside",16)
	check(car.passenger(a.position),"rider inside")
	var floor_id:String=car.data.name+".F2"
	var button:StaticBody3D=lifts.panels.buttons[floor_id].body
	if not await point(button.global_position,floor_id):
		check(false,"floor")
		return
	await segment("button",14)
	await shot("button")
	mark("ride")
	var base_yaw:=a.rotation.y
	var movement:=0
	var drift:=0.
	var deviation:=0.
	var start_ride:=a.position
	for i in 730:
		if car.current==2 and car.state==Car.State.DOOR_OPEN:break
		await segment("ride",1)
		if i>45 and i<170:
			a.rotation.y=base_yaw+smoothstep(45.,170.,i)*PI
		if i>330 and i<485:
			a.rotation.y=base_yaw+(1.-smoothstep(330.,485.,i))*PI
		if car.moving():
			movement+=1
			var diff:Vector3=a.position-start_ride
			drift=maxf(drift,Vector2(diff.x,diff.z).length())
			deviation=maxf(deviation,absf(a.position.y-car.platform.global_position.y))
			if movement==80:await shot("ride")
	meta.ride=[movement,drift,deviation,car.current]
	check(movement>0 and car.current==2 and deviation<.04,"elevator ride")
	mark("exit")
	for i in 155:
		if car.local_at_car(a.position).z<-.9:break
		await segment("exit",1,-dir)
	await segment("stop",32)
	await shot("exit")
	check(car.local_at_car(a.position).z<-.7,"rider exited")
