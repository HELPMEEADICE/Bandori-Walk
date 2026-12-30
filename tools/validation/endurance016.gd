extends "res://tools/validation/weather.gd"
const HOME:="res://reports/perf016/"
var checks:=[]
var laps:=[]
var failures:=[]
var rd:RenderingDevice

func verify(ok:bool,label:String):
	checks.append([label,ok])
	if not ok:failures.append(label)

func start(game):
	host=game
	actor=host.player
	env=host.atmosphere
	rd=RenderingServer.get_rendering_device()
	if not rd:
		get_tree().quit(2)
		return
	host.set_value("quality",2)
	await host.manager.finished
	var focus:bool="--haneoka" in args
	for id in host.manager.SCHOOLS:
		if focus and id!="HANEOKA":continue
		if id!=host.travel.school:
			host.manager.request(id)
			await host.manager.finished
		var c=host.manager.current
		slug=c.school
		host.overlay.visible=false
		var s=c.stream
		host.set_value("hour",15.)
		env.apply_weather(5,true)
		host.set_value("free_camera",true)
		var eye:Camera3D=host.photo.eye
		for n in 4:
			var wall:=[]
			var costs:=[]
			var start:=Time.get_ticks_usec()
			var late:int=s.misses
			var queued:=0
			for j in 600:
				var angle:=TAU*j/600.
				eye.position=Vector3(65.*sin(angle)-12.,25.+4.*cos(2.*angle),82.*cos(angle)-66.)
				eye.look_at(Vector3(-12.,4.,-65.),Vector3.UP)
				await RenderingServer.frame_post_draw
				var now:=Time.get_ticks_usec()
				if n>0 or j>0:wall.append((now-start)*.001)
				start=now
				costs.append(s.last_cost)
				queued=maxi(queued,s.pending.size()+s.building.size())
			wall.sort()
			costs.sort()
			laps.append({"school":slug,"lap":n+1,"frames":wall.size(),"p95":wall[569],"p99":wall[593],"max":wall[-1],"cpu_page_us":[costs[569],costs[-1]],"max_queue":queued,"late":s.misses-late,"failures":s.failures,"evictions":s.evicted,"resident":s.active.size(),"nodes":get_tree().get_node_count(),"orphans":Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),"buffers":rd.get_memory_usage(RenderingDevice.MEMORY_BUFFERS),"vram":rd.get_memory_usage(RenderingDevice.MEMORY_TOTAL)})
			print("LAP ",laps[-1])
		host.set_value("free_camera",false)
		for j in [16,2,13,5,0]:
			var entry:Dictionary=host.travel.places[j]
			var ok:bool=await host.travel.ready_to_move(entry)
			verify(ok and host.travel.move(entry),slug+" arrival "+str(j))
			await frames(12)
			verify(actor.is_on_floor(),slug+" floor "+str(j))
		verify(s.failures==0,slug+" pages")
		if id=="HANASAKIGAWA":
			for mode in [9,11,0]:
				host.set_value("inspector",mode)
				await frames(20)
				get_window().get_texture().get_image().save_png(HOME+"inspect_"+str(mode)+".png")
				verify(is_instance_valid(c.occlusion_preview)==(mode==9),"preview "+str(mode))
				verify(get_window().debug_draw=={9:Viewport.DEBUG_DRAW_DISABLED,11:Viewport.DEBUG_DRAW_DISABLE_LOD,0:Viewport.DEBUG_DRAW_DISABLED}[mode],"mode "+str(mode))
			host.overlay.visible=true
			for lang in ["en","ja","ko","zh_CN"]:
				host.set_value("language",lang)
				host.overlay.show_debug("overview")
				await frames(38)
				get_window().get_texture().get_image().save_png(HOME+"debug_"+lang+".png")
			host.overlay.close()
		var out:=FileAccess.open(HOME+("haneoka_detail.json" if focus else "endurance_fixed.json"),FileAccess.WRITE)
		out.store_string(JSON.stringify({"laps":laps,"checks":checks,"failures":failures},"  "))
		out.close()
	print("ENDURANCE_DONE ",failures)
	get_tree().quit(int(not failures.is_empty()))
