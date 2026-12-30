extends Node
# Same six views, uncapped window, fixed movement and exposure warm-up. Sample after present.
const ROOMS={"HANASAKIGAWA":"M3-450.Read","HANEOKA":"W5-A","TSUKINOMORI":"A202"}
var host:Node
var results:Dictionary={}
var tag:="after"
func start(game:Node) -> void:
	host=game
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--tag="):tag=arg.trim_prefix("--tag=")
	await host.manager.finished
	var view:=get_window()
	RenderingServer.viewport_set_measure_render_time(view.get_viewport_rid(),true)
	results={"gpu":RenderingServer.get_video_adapter_name(),"size":str(view.size),"preset":host.settings.quality,"shots":[]}
	for school in ROOMS:
		if school.to_lower()!=host.manager.current.school:
			host.manager.request(school)
			await host.manager.finished
		host.overlay.visible=false
		await sample(school.to_lower()+"_gate")
		var found:=false
		for p in host.travel.places:
			if p.id==ROOMS[school]:
				found=host.travel.move(p)
				break
		if not found:
			push_error("Missing test view "+school)
			get_tree().quit(2)
			return
		await sample(school.to_lower()+"_room")
	get_tree().quit()
func sample(id:String)->void:
	var view:=get_window()
	var rid:=view.get_viewport_rid()
	for i in 18:await RenderingServer.frame_post_draw
	var camera:=view.get_camera_3d()
	var record:={"id":id,"position":str(camera.global_position),"direction":str(-camera.global_basis.z),"load_ms":host.manager.current.load_ms}
	var metrics:={"frame_ms":[],"cpu_ms":[],"gpu_ms":[],"visible":[],"shadow":[],"triangles":[]}
	var t:=Time.get_ticks_usec()
	for i in 64:
		await RenderingServer.frame_post_draw
		var now:=Time.get_ticks_usec()
		metrics.frame_ms.append((now-t)*.001)
		t=now
		metrics.cpu_ms.append(RenderingServer.viewport_get_measured_render_time_cpu(rid))
		metrics.gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
		metrics.visible.append(view.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME))
		metrics.shadow.append(view.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME))
		metrics.triangles.append(view.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))
	for key in metrics:
		var values:Array=metrics[key]
		values.sort()
		record[key]=snappedf((values[31]+values[32])*.5,.001)
	record.p95_ms=snappedf(metrics.frame_ms[60],.001)
	record.fps=snappedf(1000./record.frame_ms,.1)
	record.samples=metrics.frame_ms
	results.shots.append(record)
	var f:=FileAccess.open("res://reports/performance/"+tag+".json",FileAccess.WRITE)
	f.store_string(JSON.stringify(results,"  "))
	f.close()
	view.get_texture().get_image().save_png("res://screenshots/performance/"+tag+"_"+id+".png")
	print("BENCH ",id," frame=",record.frame_ms," visible=",record.visible," shadow=",record.shadow," fps=",record.fps)
