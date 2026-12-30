extends SceneTree
const Lens =preload("res://apply_lens.gd")
func _initialize():
	go.call_deferred()
func go():
	var cams:Array=JSON.parse_string(FileAccess.get_file_as_string("res://samples.json"))
	var vp:=SubViewport.new()
	root.add_child(vp)
	var cam:=Camera3D.new()
	vp.add_child(cam)
	cam.current=true
	var maxima:={}
	var worst:={}
	var fail:=0
	for c in cams:
		vp.size=Vector2i(c[1],c[2])
		var d:Dictionary=c[3]
		Lens.install(cam,Transform3D.IDENTITY,d)
		var key:String=d.type+"_"+str(c[1])+"x"+str(c[2])
		var mx:float=maxima.get(key,0.)
		for p:Vector3 in [Vector3(0,0,-7),Vector3(.1,-.2,-1.3),Vector3(-.41,.925,-10)]:
			var screen:=cam.unproject_position(p)
			var calc:Vector2=Vector2(d.principal_px[0],d.principal_px[1])+Vector2(p.x,-p.y)*float(d.pixels_per_unit)/(1. if d.type=="orthogonal" else -p.z)
			var err:=screen.distance_to(calc)
			if err>mx:
				worst[key]=[c[0],screen,calc,cam.get_camera_projection()]
				mx=err
			if err>.02:fail+=1
		maxima[key]=mx
	var file:=FileAccess.open("res://results.json",FileAccess.WRITE)
	file.store_string(JSON.stringify({"maxima":maxima,"worst":worst,"failures":fail,"profiles":cams.size(),"engine":Engine.get_version_info().string},"  "))
	file.close()
	print(maxima," failures=",fail)
	quit(0 if fail==0 else 1)

