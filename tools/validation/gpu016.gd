extends "res://tools/validation/weather.gd"
func start(game):
	host=game
	env=host.atmosphere
	actor=host.player
	host.set_value("quality",2)
	host.set_value("hour",0.)
	await host.manager.finished
	host.overlay.visible=false
	env.apply_weather(5,true)
	await frames(65)
	print("CAPTURE_DRAW ",get_window().get_render_info(0,2)," ",get_window().get_render_info(1,2))
	print("CAPTURE_INIT ",GDExtensionManager.load_extension("res://.work/p16/capture.gdextension"))
	await frames(30)
	print("CAPTURE_DONE")
	get_tree().quit()
