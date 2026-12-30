extends Node
var host:Node
var results:={}
func sample(label:String)->void:
	for i in 100:await RenderingServer.frame_post_draw
	var prev:=Time.get_ticks_usec()
	var times:=[]
	var memory:=OS.get_static_memory_usage()
	for i in 360:
		await RenderingServer.frame_post_draw
		var now:=Time.get_ticks_usec()
		times.append((now-prev)*.001)
		prev=now
	times.sort()
	results[label]={"p50_ms":times[180],"p95_ms":times[342],"p99_ms":times[356],"max_ms":times.max(),"static_delta":OS.get_static_memory_usage()-memory,"calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"state":host.manager.current.seats.state}
	print("TIMES ",label," ",results[label])

func start(game:Node)->void:
	host=game
	await host.manager.finished
	var sys:Node=host.manager.current.seats
	var actor:Node=host.player
	await sys.command("seat_window")
	var s:Dictionary=sys.by_source["Year2.M2-360.Chair~004"][0]
	actor.rotation.y=atan2(-s.f.x,-s.f.z)
	actor.view_pitch.rotation.x=-.08
	await sample("standing")
	if not sys.begin(s):
		get_tree().quit(2)
		return
	for i in 175:await get_tree().physics_frame
	await sample("seated")
	var saved:Vector3=actor.position
	var eye:Vector3=actor.camera.global_position
	# Accelerated two-hour state endurance. Render only at checkpoints.
	actor.set_physics_process(false)
	var max_drift:=0.
	var max_eye:=0.
	for i in 216000:
		sys.tick(1./30.,false)
		max_drift=maxf(max_drift,actor.position.distance_to(saved))
		max_eye=maxf(max_eye,actor.view.current.origin.distance_to(eye))
		if i%6000==0:await get_tree().process_frame
	results.endurance={"state":sys.state,"max_drift_m":max_drift,"max_eye_delta_m":max_eye,"simulated_seconds":7200,"ticks":216000}
	actor.set_physics_process(true)
	sys.leave()
	for i in 190:await get_tree().physics_frame
	results.exit=sys.state
	print("ENDURANCE ",results.endurance," ",sys.state)
	var f:=FileAccess.open("res://reports/seats/frame_times.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(results,"  "))
	f.close()
	get_tree().quit()
