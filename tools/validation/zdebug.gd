extends "res://tools/validation/weather.gd"

func start(game):
	host=game
	actor=host.player
	env=host.atmosphere
	host.set_value("quality",2)
	host.set_value("freeze_time",true)
	host.set_value("freeze_weather",true)
	await host.manager.finished
	for k in 3:
		if k:
			host.manager.request(host.manager.SCHOOLS[k])
			await host.manager.finished
		slug=host.manager.current.school
		var folder="res://reports/z17/"+slug+"_"
		host.overlay.show_debug("inspector")
		if k==0:
			for code in ["en","ja","ko","zh_CN"]:
				host.set_value("language",code)
				await frames(8)
				get_window().get_texture().get_image().save_jpg(folder+code+".jpg",.96)
		await frames(12)
		get_window().get_texture().get_image().save_jpg(folder+"del.jpg",.96)
		host.overlay.close()
		host.overlay.visible=false
		await frames(18)
		for mode in [0,3,16,17,18,23,21,22,0,20,19]:
			host.set_value("inspector",mode)
			if mode==19:
				host.perform("z_next")
				print("REVIEW ",slug," ",host.inspector.rows.size())
			await frames(9)
			for j in 3:
				actor.view_pitch.rotation.x+=.0006
				await frames(1)
			get_window().get_texture().get_image().save_jpg(folder+"debug"+str(mode)+".jpg",.95)
			print("MODE ",mode)
		host.set_value("inspector",0)
		host.set_value("free_camera",false)
		host.overlay.visible=true
	print("DEBUG_DONE")
	get_tree().quit()
