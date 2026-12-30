extends Node
var OUT:="res://reports/perf016/tour/" if "--p16" in OS.get_cmdline_user_args() else "res://reports/motion015/"
const SRC:="res://.work/motion015/cc/"
var host:Node
var a:CharacterBody3D
var av:Node
var logs:FileAccess
var current:=""
var last:=[Vector3.ZERO,Vector3.ZERO]
var locked:=[false,false]
var prev_rot:Array=[]
var frames:=0
var failures:Array=[]
var last_serial:=-1
var records:=[]
var steps:=0
var suite:=""
var shots:=[]

func check(val:bool,label:String)->void:
	if not val:
		if label not in failures:failures.append(label)
		printerr("AVATAR_FAIL ",label)

func key(code:Key,down:=true)->void:
	var event:=InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.pressed=down
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	if down and code!=KEY_C:key(code,false)

func read_avatar(path:String)->bool:
	var full:=ProjectSettings.globalize_path(path)
	if av.load_avatar(full):host.set_value("third_person",true)
	var ok:bool=av.model!=null and av.visible_path==full
	check(ok,"load "+path+" "+av.last_error)
	if not ok:return false
	var m:Node3D=av.model
	print("IMPORTED ",m.title," ",m.version," ",m.height," / ",m.bones.size()," / ",m.spring_count," / ",m.toon_count)
	records.append([m.title,m.version,m.height,m.bones.size(),m.spring_count,m.toon_count])
	last_serial=-1
	prev_rot.clear()
	locked=[false,false]
	return true

func shot(id:String)->void:
	if DisplayServer.get_name()=="headless":return
	await RenderingServer.frame_post_draw
	var im:=get_viewport().get_texture().get_image()
	im.save_png(OUT+id+".png")
	shots.append(id)

func observe()->void:
	var r=av.rig
	var mm=av.mm
	var sk:Skeleton3D=r.sk
	var change:=0.
	var bone:=""
	var slip:=[-1.,-1.]
	var under:=[0.,0.]
	var row:=[frames,host.travel.school,current]
	for j in 2:
		var p:Vector3=r.point(r.CHAINS[j][2])
		if locked[j] and r.locked[j]:slip[j]=Vector2(p.x-last[j].x,p.z-last[j].z).length()*1000.
		if a._on_surface:
			# Independent post-solve probe at the actual ankle projection.
			var origin:=Vector3(p.x,a.position.y+.41,p.z)
			var ray:=PhysicsRayQueryParameters3D.create(origin,origin-Vector3.UP*.97,a.SOLIDS,[a.get_rid()])
			var hit:=a.get_world_3d().direct_space_state.intersect_ray(ray)
			if not hit.is_empty() and hit.normal.y>.53:under[j]=maxf(0.,hit.position.y+r.sole[j]-p.y)*1000.
		last[j]=p
		locked[j]=r.locked[j]
	var rotations:=[]
	for id in r.ids:
		if id<0:continue
		var q:=sk.get_bone_pose_rotation(id)
		if prev_rot.size()>rotations.size():
			var jump:=rad_to_deg(q.angle_to(prev_rot[rotations.size()]))
			if jump>change:
				change=jump
				bone=sk.get_bone_name(id)
		rotations.append(q)
	prev_rot=rotations
	var us:int=mm.last_us if mm.serial!=last_serial else 0
	last_serial=mm.serial
	if r.touch!=0.:steps+=1
	row.append_array([a.position.x,a.position.y,a.position.z,r.speed,mm.frame,mm.clip.get("content","idle"),mm.cost,us,slip[0],slip[1],under[0],under[1],change,r.touch,av.distance,int(a._on_surface),r.reach_time,bone])
	logs.store_csv_line(PackedStringArray(row))
	frames+=1

func segment(id:String,n:int,move:=Vector3.ZERO,fast:=false,jump:=false)->void:
	current=id
	a.drive(move,fast,jump)
	for i in n:
		await get_tree().physics_frame
		observe()
	logs.flush()

func start(game:Node)->void:
	host=game
	a=host.player
	av=host.avatar
	await host.manager.finished
	suite="study_logic" if DisplayServer.get_name()=="headless" else "study"
	logs=FileAccess.open(OUT+suite+".csv",FileAccess.WRITE)
	logs.store_line("tick,school,stage,x,y,z,speed,frame,clip,cost,search_us,Lslide_mm,Rslide_mm,Lbelow_mm,Rbelow_mm,rotation_deg,touch,arm,grounded,reach,bone")
	check(not av.model and not host.settings.third_person,"no default")
	if not read_avatar(SRC+"HairSample_Female.vrm"):
		finish()
		return
	await segment("settle",34)
	await shot("start")
	await segment("walk",75,Vector3.FORWARD)
	await shot("walk")
	await segment("sprint",65,Vector3.FORWARD,true)
	await shot("run")
	await segment("reverse",50,Vector3.BACK)
	await shot("turn")
	await segment("stop",40)
	await shot("front")
	host.overlay.show_debug("avatar")
	for i in 8:await get_tree().process_frame
	await shot("wardrobe")
	host.overlay.show_debug("matching")
	for i in 8:await get_tree().process_frame
	await shot("monitor")
	host.overlay.close()
	if read_avatar(SRC+"HairSample_Male.vrm"):
		await segment("settle",28)
		await segment("walkB",65,Vector3.FORWARD)
		await shot("second")
	if read_avatar(SRC+"HairSample_Female_1.vrm"):
		await segment("settle",28)
		await segment("walk1",65,Vector3.FORWARD)
		await shot("vrm1")
	finish()

func finish()->void:
	logs.close()
	var f:=FileAccess.open(OUT+suite+".json",FileAccess.WRITE)
	f.store_string(JSON.stringify({"imports":records,"steps":steps,"shots":shots,"failures":failures,"frames":frames}, "  "))
	f.close()
	print("AVATAR_END ",frames," ",failures)
	close_suite()

func close_suite()->void:
	if DisplayServer.get_name()=="headless":
		# Give the dummy audio thread time to release pending WAV voices.
		host.audio_mix.process_mode=Node.PROCESS_MODE_DISABLED
		for kind in ["AudioStreamPlayer","AudioStreamPlayer3D"]:
			for sound in host.find_children("*",kind,true,false):sound.stop()
		OS.delay_msec(100)
	host._quit()
