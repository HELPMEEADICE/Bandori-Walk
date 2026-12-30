extends SceneTree
## Run in a real graphics session. No editor previews, upscaling or compositing.
const Manager=preload("res://scripts/world/school_manager.gd")
const Env=preload("res://tools/validation/lighting_probe.gd")
const Host=preload("res://tools/validation/probe_host.gd")
func _initialize()->void:
	call_deferred("run")
func run()->void:
	var host:=Host.new()
	root.add_child(host)
	var manager:=Manager.new()
	host.add_child(manager)
	var atmosphere:=Env.new()
	host.add_child(atmosphere)
	manager.setup(host,host.actor,atmosphere)
	manager.failed.connect(func(_k):quit(3))
	var args:=OS.get_cmdline_user_args()
	for school in Manager.SCHOOLS:
		if args.size()>0 and not args.has(school.to_lower()):continue
		manager.request(school)
		await manager.finished
		for i in 10:await process_frame
		var image:=root.get_texture().get_image()
		var name:String="res://screenshots/import_"+school.to_lower()+".png"
		image.save_png(name)
		print("GPU ",name," ",image.get_size()," ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," draws / ",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)," tri / VRAM ",Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	host.queue_free()
	await process_frame
	quit()


