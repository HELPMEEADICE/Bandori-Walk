extends Node
# Measure moving frusta separately from the fixed-view timing samples.
func start(host:Node)->void:
	await host.manager.finished
	var data:={}
	var view:=get_window()
	for school in ["HANASAKIGAWA","HANEOKA","TSUKINOMORI"]:
		if school.to_lower()!=host.manager.current.school:
			host.manager.request(school)
			await host.manager.finished
		host.overlay.visible=false
		var start_yaw:float=host.player.rotation.y
		for i in 20:await RenderingServer.frame_post_draw
		var frames:=[]
		var visible:=[]
		var times:=[]
		var t:=Time.get_ticks_usec()
		for i in 180:
			host.player.rotation.y=start_yaw+deg_to_rad(2.*(i+1))
			await RenderingServer.frame_post_draw
			var now:=Time.get_ticks_usec()
			var dt:=snappedf((now-t)*.001,.001)
			t=now
			var calls:=view.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
			var shadow:=view.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW,Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
			frames.append([(i+1)*2,dt,calls,shadow])
			visible.append(calls)
			times.append(dt)
		times.sort()
		data[school]={"columns":["yaw_deg","frame_ms","visible_draws","shadow_draws"],"samples":frames,"median_ms":times[89],"p95_ms":times[170],"max_ms":times.back(),"min_visible":visible.min(),"max_visible":visible.max()}
		print("PAN ",school," p95=",times[170]," visible=",visible.min(),"..",visible.max())
	var f:=FileAccess.open("res://reports/performance/pan.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	get_tree().quit()
