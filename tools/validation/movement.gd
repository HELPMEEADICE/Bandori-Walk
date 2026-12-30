extends Node
const OUT="res://reports/movement/"
var game:Node
var actor:CharacterBody3D
var cam:Camera3D
var tag:="matrix"
var render_rows:Array=[]
var recording:=false
var image_id:=0
var filming:=false
var results:={}
var errors:Array=[]
const IMAGES="res://screenshots/movement/sequence/"

var rows:Array=[]
var frames:=0

func start(host:Node) -> void:
	game=host
	actor=game.player
	cam=actor.camera
	await game.manager.finished
	game.overlay.visible=false
	filming="--film" in OS.get_cmdline_user_args()
	if filming:
		tag="film"
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(IMAGES))
		RenderingServer.frame_post_draw.connect(_capture)
	elif tag=="matrix":
		game.set_value("resolution",Vector2i(960,540))
		game.set_value("quality",0)
		game.set_value("shadows",false)
		game.set_value("view_distance",42.)
	for school in game.manager.SCHOOLS:
		if school!=game.travel.school:
			game.manager.request(school)
			await game.manager.finished
		print("CAMERA_TEST ",school)
		if tag=="campus":
			Engine.max_fps=60
			var route=load("res://tools/validation/walk.gd").new()
			add_child(route)
			route.host=game
			route.walker=actor
			route.campus=game.manager.current
			route.active_school=school.to_lower()
			route.action_mode=true
			route.config={"start-closed":true,"one-way":true}
			var paths=JSON.parse_string(FileAccess.get_file_as_string("res://reports/navigation/"+route.active_school+"_paths.json")).paths
			var sample:String=route.EXAMPLES[route.active_school][0]
			route.routes[sample]=paths[sample].slice(0,4 if school=="TSUKINOMORI" else 3)
			var gate:Dictionary=await route._route(sample)
			results[school]=gate
			check(gate.pass_ and not gate.activated.is_empty(),"gate "+school)
			actor.release_drive()
			route.queue_free()
			await stairs(school)
		elif filming:
			await trial(30)
			await stairs(school)
		else:
			for rate in [30,60,120,144]:await trial(rate)
		save()
	if tag=="matrix":await edge_cases()
	save()
	print("MOTION_DONE ",errors)
	get_tree().quit(0 if errors.is_empty() else 1)

func _capture() -> void:
	if recording:
		var img:=get_viewport().get_texture().get_image()
		if img.save_jpg(IMAGES+"%05d.jpg"%image_id,.96)!=OK:errors.append("frame "+str(image_id))
		image_id+=1

func save() -> void:
	var f:=FileAccess.open(OUT+tag+".json",FileAccess.WRITE)
	f.store_string(JSON.stringify({"engine":Engine.get_version_info().string,"driver":RenderingServer.get_current_rendering_driver_name(),"screen":get_window().size,"results":results,"errors":errors,"images":image_id},"  "))
	f.close()


func _process(_dt:float) -> void:
	if recording:
		frames+=1
		var p:=cam.global_position
		render_rows.append([Time.get_ticks_usec(),rows.size(),Engine.get_physics_interpolation_fraction(),p.x,p.y,p.z,cam.global_rotation_degrees.x,cam.global_rotation_degrees.z,cam.fov])

func trial(rate:int) -> void:
	Engine.max_fps=rate
	game.return_gate()
	for i in 30:await get_tree().physics_frame
	rows.clear()
	render_rows.clear()
	var impacts:int=actor.view.impact_count
	recording=true
	frames=0
	var begin:=Time.get_ticks_usec()
	await segment("walk",60,["forward"])
	await segment("run",48,["forward","sprint"])
	await segment("brake",42,[])
	await segment("right",30,["right"])
	await segment("reverse",30,["left"])
	await segment("jump",1,["jump"])
	await segment("land",83,[])
	await segment("duck",45,["forward","crouch"])
	await segment("rise",45,[])
	await segment("turn",12,[])
	await segment("rest",48,[])
	recording=false
	var seconds:=(Time.get_ticks_usec()-begin)*.000001
	var id:String=tag+"_"+game.travel.school.to_lower()+"_"+str(rate)
	var f:=FileAccess.open(OUT+id+".csv",FileAccess.WRITE)
	f.store_line("stage,tick,frame,x,y,z,vx,vy,vz,eye_x,eye_y,eye_z,pitch,yaw,roll,fov,height,floor,phase,weight,impact")
	for row in rows:f.store_csv_line(PackedStringArray(row))
	f.close()
	f=FileAccess.open(OUT+id+"_render.csv",FileAccess.WRITE)
	f.store_line("us,tick,alpha,x,y,z,pitch,roll,fov")
	for row in render_rows:f.store_csv_line(PackedStringArray(row))
	f.close()
	results[id]={"frames":frames,"fps":frames/seconds,"ticks":rows.size(),"impacts":actor.view.impact_count-impacts,"lifts":game.manager.current.data.lifts.get("cars",{}).size()}
	if results[id].impacts!=1:errors.append("jump "+id)
	print("TRIAL ",id," frames=",frames," fps=",frames/seconds," samples=",rows.size())

func segment(label:String,n:int,keys:Array) -> void:
	for key in keys:Input.action_press(key)
	for i in n:
		if label=="turn":actor.look(Vector2(72,-4))
		await get_tree().physics_frame
		var p:=actor.position
		var v:=actor.velocity
		# Sample the fixed-step pose, not the last displayed subframe.
		var pose=actor.view.current
		var e:Vector3=pose.origin-p
		var r:Vector3=Vector3(actor.view_pitch.rotation_degrees.x,actor.rotation_degrees.y,0.)+pose.lean+pose.step+Vector3.RIGHT*pose.landing*5.
		rows.append([label,rows.size(),frames,p.x,p.y,p.z,v.x,v.y,v.z,e.x,e.y,e.z,r.x,r.y,r.z,game.settings.fov+pose.zoom,actor.volume.height,int(actor.is_on_floor()),actor.view.phase,actor.view.weight,pose.landing])
	for key in keys:Input.action_release(key)


func check(flag:bool,id:String) -> void:
	if not flag:errors.append(id)

func edge_cases() -> void:
	game.return_gate()
	Engine.max_fps=120
	var p:Vector3=actor.gate
	await segment("settle",20,[])
	# Temporary collision fixtures are isolated to the QA scene.
	var wall:=StaticBody3D.new()
	var shape:=CollisionShape3D.new()
	var box:=BoxShape3D.new()
	box.size=Vector3(4.,3.,.12)
	shape.shape=box
	wall.add_child(shape)
	add_child(wall)
	wall.position=p+Vector3(0.,1.5,-1.15)
	await segment("wall",110,["forward","sprint"])
	var phase:float=actor.view.phase
	await segment("wall",30,["forward","sprint"])
	check(absf(actor.view.phase-phase)<.001 and actor.view.weight<.001 and absf(cam.fov-game.settings.fov)<.01,"wall")
	results.wall={"weight":actor.view.weight,"phase_change":actor.view.phase-phase,"fov":cam.fov}
	await segment("duck",30,["crouch"])
	box.size=Vector3(3.,.15,3.)
	wall.position=actor.position+Vector3.UP*1.22
	await segment("ceiling",36,[])
	results.ceiling={"capsule":actor.volume.height,"eye":cam.global_position.y-actor.position.y}
	check(actor.volume.height<1.15 and cam.global_position.y-actor.position.y<1.12,"clearance")
	wall.queue_free()
	await segment("clear",30,[])
	check(actor.volume.height>1.64,"stand")
	game.return_gate()
	game.set_value("motion_preset",3)
	await segment("static",50,["forward","sprint"])
	check(actor.view.current.lean.is_zero_approx() and actor.view.current.step.is_zero_approx() and absf(cam.fov-game.settings.fov)<.001 and absf(cam.global_position.y-actor.position.y-1.55)<.001,"static")
	for preset in [0,1,2,3]:
		game.set_value("motion_preset",preset)
		for field in game.Preferences.MOTION:check(game.settings[field]==game.Preferences.MOTION[field][preset],field)
	game.set_value("motion_preset",1)
	game.return_gate()
	await segment("idle",15,[])
	await segment("diagonal",32,["forward","right"])
	var diagonal:=actor.velocity.length()
	check(diagonal<=1.801 and diagonal>1.5,"diagonal")
	await segment("back",55,["backward"])
	var back:=actor.velocity.length()
	check(absf(back-1.332)<.01,"back")
	results.direction={"diagonal":diagonal,"back":back}
	var pref=game.Preferences.new()
	var path="res://.work/motion_test.cfg"
	pref.setup({},true,path)
	pref.nodisk=false
	pref.values.inertia=.37
	pref.values.dynamic_fov=false
	pref.values.motion_preset=2
	pref.mark()
	pref.flush()
	var saved=game.Preferences.new()
	saved.setup({},false,path)
	check(saved.values.motion_preset==2 and saved.values.inertia==.37 and not saved.values.dynamic_fov,"persist")
	check(saved.validated("damping",NAN)==.76 and saved.validated("lean",999.)==2.,"limits")

# Camera study on the same flights as the full route test. Only cut at the landings.
func stairs(school:String) -> void:
	var anchors:Dictionary={
		"HANASAKIGAWA":[Vector3(4.1725,0.,-24.65),Vector3(4.1725,1.8,-20.26)],
		"HANEOKA":[Vector3(1.62,.36,-40.86),Vector3(1.52,2.16,-36.4)],
		"TSUKINOMORI":[Vector3(-26.86,.30,-4.71),Vector3(-22.25,2.4,-5.55)]
	}
	var pts:Array=anchors[school]
	for descending in [false,true]:
		var start_pos:Vector3=pts[0]
		var finish:Vector3=pts[1]
		var direction:=finish-start_pos
		direction.y=0.
		var id:=school.to_lower()+("_down" if descending else "_up")
		if not game.travel.move({"p":start_pos,"yaw":atan2(-direction.x,-direction.z),"pitch":-.46 if descending else .07}):
			errors.append(id+" start")
			return
		for i in 24:await get_tree().physics_frame
		var impacts:int=actor.view.impact_count
		rows.clear()
		frames=0
		render_rows.clear()
		recording=true
		for i in 225:
			if (finish-actor.position).dot(direction.normalized())<.16:break
			await segment(id,1,["forward"])
		await segment("stop",26,[])
		recording=false
		var missed:=finish.distance_to(actor.position)
		var f:=FileAccess.open(OUT+tag+"_"+id+".csv",FileAccess.WRITE)
		f.store_line("stage,tick,frame,x,y,z,vx,vy,vz,eye_x,eye_y,eye_z,pitch,yaw,roll,fov,height,floor,phase,weight,impact")
		for row in rows:f.store_csv_line(PackedStringArray(row))
		f.close()
		results[id]={"start":start_pos,"goal":finish,"actual":actor.position,"miss":missed,"impacts":actor.view.impact_count-impacts,"frames":frames}
		check(missed<.32 and actor.view.impact_count==impacts,id)
		print("FLIGHT ",id,results[id])
		pts.reverse()
