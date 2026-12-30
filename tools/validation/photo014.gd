extends Node
## --resolution 1280x720 --fixed-fps 60 -- --qa --suite=photo014
## Source camera poses. The optics use Godot's vertical 24 mm film gate.
const VIEWS:={"hanasakigawa":["13_desk",.84],"haneoka":["12_desk",1.44],"tsukinomori":["19_instrument",1.39]}
const OUT:="res://reports/render014/photo/"
var failures:Array=[]
var details:Dictionary={}
var slug:String
var host:Node

func _frames(frames:int)->void:
	for i in frames:await RenderingServer.frame_post_draw

func _vec(v:Array)->Vector3:
	return Vector3(v[0],v[1],v[2])

func _shot(label:String,large:=false)->float:
	await _frames(18)
	var id:=slug+"_"+label
	var output:=OUT+id+".png"
	host.photo.take(large,output)
	var r:Array=await host.photo.captured
	if r[1]!=get_window().size*(2 if large else 1):
		failures.append(id+" incorrect file dimensions "+str(r[1]))
		return -1.
	var img:=Image.load_from_file(output)
	var energy:=0.
	var n:=0
	for i in range(4,img.get_width(),11):
		for j in range(4,img.get_height(),11):
			energy+=img.get_pixel(i,j).get_luminance()
			n+=1
	var cam:Camera3D=host.photo.eye
	details[id]={"dimensions":str(r[1]),"focus_m":host.photo.focus_m,"dof":cam.attributes is CameraAttributesPhysical,
		"fov":cam.fov,"pose":str(cam.global_transform),"mean_display_luma":energy/n,"ev":host.settings.photo_ev,
		"aperture":host.settings.aperture,"mm":host.settings.focal_length}
	print("PHOTO ",id," ",details[id])
	return energy/n

func _test()->void:
	var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://reports/cameras/"+slug+".json"))
	var frame:Dictionary={}
	for c in data.cameras:
		if c.id==VIEWS[slug][0]:frame=c
	if frame.is_empty():
		failures.append(slug+" camera missing")
		return
	host.set_value("hour",frame.hour)
	host.atmosphere.apply_weather(0,true)
	host.set_value("free_camera",true)
	host.set_value("grid",true)
	host.set_value("dof",false)
	host.set_value("autofocus",false)
	host.set_value("focal_length",12./tan(deg_to_rad(frame.fov)*.5))
	host.set_value("aperture",1.4)
	host.set_value("photo_ev",0.)
	var cam:Camera3D=host.photo.eye
	cam.global_transform=Transform3D(Basis(_vec(frame.basis[0]),_vec(frame.basis[1]),_vec(frame.basis[2])),_vec(frame.origin))
	host.atmosphere.force_update()
	await _frames(36)
	await _shot("clear")
	if absf(cam.fov-frame.fov)>.005:failures.append(slug+" incorrect projection")
	host.set_value("focus_distance",VIEWS[slug][1])
	host.set_value("dof",true)
	var base:=await _shot("manual")
	if absf(cam.fov-frame.fov)>.005 or not cam.attributes is CameraAttributesPhysical:
		failures.append(slug+" lens switch failed")
	if slug=="haneoka":
		host.set_value("photo_ev",1.)
		var bright:=await _shot("plus")
		host.set_value("photo_ev",-1.)
		var dim:=await _shot("minus")
		if bright<=base+.025 or dim>=base-.025:failures.append(slug+" EV response")
		host.set_value("photo_ev",0.)
		await _shot("large",true)
	host.set_value("autofocus",true)
	var trace:Array=[]
	for i in 90:
		await _frames(1)
		trace.append(host.photo.focus_m)
	details[slug+"_focus_m"]=trace
	await _shot("auto")
	host.set_value("dof",false)
	host.set_value("free_camera",false)
	await _frames(4)
	if get_viewport().get_camera_3d()!=host.player.camera or not is_equal_approx(host.photo.ev_gain(),1.):
		failures.append(slug+" return to walker failed")

func start(game:Node)->void:
	host=game
	if RenderingServer.get_rendering_device()==null:
		push_error("A real renderer is required")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	host.set_value("audio_bgm",0)
	await host.manager.finished
	for id in host.manager.SCHOOLS:
		if host.travel.school!=id:
			host.manager.request(id)
			await host.manager.finished
		slug=id.to_lower()
		await _test()
	var report:=FileAccess.open(OUT+"measurements.json",FileAccess.WRITE)
	report.store_string(JSON.stringify({"results":details,"failures":failures,"adapter":RenderingServer.get_video_adapter_name()}, "  "))
	report.close()
	print("PHOTO END ",failures)
	get_tree().quit(0 if failures.is_empty() else 1)
