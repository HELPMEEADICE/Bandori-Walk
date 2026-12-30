extends Node
# Demand separate live texture and buffer counters, in addition to VMA heap capacity.
var records=[]
func start(host):
	host.set_value("audio_bgm",0)
	host.set_value("weather",4)
	host.set_value("transition",.3)
	await host.manager.finished
	var device=RenderingServer.get_rendering_device()
	if not device:
		push_error("Memory sampling requires a real RenderingDevice")
		get_tree().quit(2)
		return
	var folder:="res://reports/render014/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	for i in 49:
		if i>0:
			host.manager.request(host.manager.SCHOOLS[i%3])
			await host.manager.finished
		for frame in 18:await RenderingServer.frame_post_draw
		var snap={"load":i,"id":host.manager.current.school,
			"textures":device.get_memory_usage(RenderingDevice.MEMORY_TEXTURES)/1048576.,
			"buffers":device.get_memory_usage(RenderingDevice.MEMORY_BUFFERS)/1048576.,
			"total":device.get_memory_usage(RenderingDevice.MEMORY_TOTAL)/1048576.,
			"nodes":get_tree().get_node_count(),"resources":Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)}
		if device.has_method("get_driver_memory_report"):snap.driver=str(device.call("get_driver_memory_report")).left(1500)
		records.append(snap)
		print("HEAP ",JSON.stringify(snap))
		var f=FileAccess.open(folder+"memory.json",FileAccess.WRITE)
		f.store_string(JSON.stringify(records,"  "))
		f.close()
	get_tree().quit()
