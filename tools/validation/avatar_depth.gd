extends "res://tools/validation/avatar015.gd"
## Graphical regression for the rear chase camera. Run with --fixed-fps 60
## and -- --qa --suite=avatar_depth --qa-vrm=<absolute path>.

func stage(label:String,count:int,dist:float,running:bool,record:Array)->void:
	host.set_value("orbit_distance",dist)
	a.drive(Vector3.FORWARD if running else Vector3.ZERO,running)
	var partial:=0
	var low:=1.
	var high:=0.
	var peak_speed:=0.
	var transparent:=false
	for i in count:
		await RenderingServer.frame_post_draw
		var p:float=av.model._fade
		if p>.001 and p<1.:partial+=1
		low=minf(low,p)
		high=maxf(high,p)
		peak_speed=maxf(peak_speed,Vector2(a.velocity.x,a.velocity.z).length())
		for mesh in av.model.meshes:
			transparent=transparent or mesh.transparency!=0.
		if i in record:
			var origin:Vector3=a.global_position+Vector3.UP*a.volume.height*.62
			print(label,i," velocity ",a.velocity.length()," dist ",a.camera.global_position.distance_to(origin)," fade ",p)
			check(get_viewport().get_texture().get_image().save_png(OUT+label+str(i)+".png")==OK,"capture "+label)
	print(label," partial ",partial," range ",low," to ",high)
	check(not transparent,label+" used instance transparency")
	if running:check(peak_speed>4.5,"reach sprint speed")
	if label in ["sprint","stop"]:check(low==1.,label+" lost coverage")
	match label:
		"near","wall":
			check(av.model._fade>.001 and av.model._fade<1.,label+" should fade")
		"inside","first":
			check(av.model._fade==0.,label+" should hide")
		_:
			check(av.model._fade==1.,label+" should settle at full coverage")
	for mesh in av.model.meshes:
		check(mesh.visible==(av.model._fade>.001),label+" mesh visibility")

func start(game:Node)->void:
	host=game
	a=host.player
	av=host.avatar
	await host.manager.finished
	var tag:=OS.get_environment("FADE_TAG")
	OUT="res://.work/fadefix/"+(tag if tag.is_valid_identifier() else "regression")+"/"
	check(DisplayServer.get_name()!="headless","requires graphics")
	check(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))==OK,"output directory")
	var path:=OS.get_environment("VRM_PATH")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--qa-vrm="):path=arg.trim_prefix("--qa-vrm=")
	host.set_value("orbit_distance",1.72)
	host.set_value("sprint_speed",4.8)
	if not failures.is_empty() or not read_avatar(path if path else SRC+"HairSample_Female_1.vrm"):
		get_tree().quit(1)
		return
	await stage("idle",50,1.72,false,[45])
	await stage("sprint",84,1.72,true,[10,34,48,75])
	await stage("stop",42,1.72,false,[4,35])
	await stage("near",42,1.30,false,[35])
	host.overlay.show_debug("avatar")
	for i in 8:await get_tree().process_frame
	await shot("wardrobe")
	host.overlay.close()
	await stage("inside",30,.75,false,[25])
	await stage("far",60,2.68,false,[59])
	# Put a collider between the camera and the avatar without changing zoom.
	var wall:=StaticBody3D.new()
	var collider:=CollisionShape3D.new()
	var box:=BoxShape3D.new()
	box.size=Vector3(3.,2.4,.1)
	collider.shape=box
	wall.add_child(collider)
	host.add_child(wall)
	wall.global_position=a.global_position+Vector3.UP+a.global_basis.z*1.35
	await stage("wall",20,2.68,false,[16])
	wall.queue_free()
	await stage("clear",50,2.68,false,[49])
	host.set_value("third_person",false)
	await stage("first",30,2.68,false,[])
	host.set_value("third_person",true)
	await stage("third",30,2.68,false,[29])
	print("AVATAR_DEPTH failures ",failures)
	if failures.is_empty():host._quit()
	else:get_tree().quit(1)
