extends "res://tools/validation/perf016.gd"

func start(game):
	host=game
	env=host.atmosphere
	actor=host.player
	rd=RenderingServer.get_rendering_device()
	dir="res://reports/z17/"+OS.get_environment("ZTAG")+"/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	results={"gpu":RenderingServer.get_video_adapter_name(),"views":[],"loads":host.manager.history}
	host.set_value("quality",2)
	host.set_value("hour",12.)
	host.set_value("freeze_time",true)
	host.set_value("freeze_weather",true)
	await host.manager.finished
	for k in 3:
		if k:
			host.manager.request(host.manager.SCHOOLS[k])
			await host.manager.finished
		slug=host.manager.current.school
		host.overlay.visible=false
		env.weather.rng.seed=137
		env.apply_weather(0,true)
		actor.view_pitch.rotation.x=.17
		await take("gate",120)
		host.set_value("free_camera",true)
		await take("flight",210)
		host.set_value("free_camera",false)
		classroom()
		await take("room",120)
		var file=FileAccess.open(dir+"data.json",FileAccess.WRITE)
		file.store_string(JSON.stringify(results))
		file.close()
	print("BENCH_DONE")
	get_tree().quit()
