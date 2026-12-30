extends SceneTree

func _initialize() -> void:
	var src := {
		"engine": Engine.get_version_info(),
		"display": DisplayServer.get_name(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"driver": RenderingServer.get_current_rendering_driver_name(),
		"device": RenderingServer.get_video_adapter_name(),
		"vendor": RenderingServer.get_video_adapter_vendor(),
		"version": RenderingServer.get_video_adapter_api_version(),
		"screen": str(DisplayServer.screen_get_size()),
		"dpi": DisplayServer.screen_get_dpi(),
		"system": OS.get_name(),
		"processor": OS.get_processor_name(),
		"memory": OS.get_memory_info()
	}
	print(JSON.stringify(src))
	var out := FileAccess.open("res://reports/renderer.json", FileAccess.WRITE)
	out.store_string(JSON.stringify(src,"  "))
	out.close()
	quit()

