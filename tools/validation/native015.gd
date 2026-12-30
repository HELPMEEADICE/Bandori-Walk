extends Node
func start(host:Node)->void:
	await host.manager.finished
	get_window().title="Bandori Walk 0.1.5 • VRM"
	var av:Node=host.avatar
	var result:={"empty":av.model==null,"native":av.picker.use_native_dialog,"dialog_supported":DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)}
	var until:=Time.get_ticks_msec()+180000
	while not av.model and Time.get_ticks_msec()<until:await get_tree().process_frame
	if not av.model:
		print("No file selected")
		host._quit()
		return
	for i in 64:await get_tree().physics_frame
	result.title=av.model.title
	result.third_person=host.settings.third_person
	result.ready=host.player.input_enabled
	var prefs=host.Preferences.new()
	var location:="res://.work/motion015/preferences.cfg"
	prefs.setup({},true,location)
	prefs.nodisk=false
	prefs.values.avatar_path=host.settings.avatar_path
	prefs.values.third_person=host.settings.third_person
	prefs.mark()
	prefs.flush()
	var saved=host.Preferences.new()
	saved.setup({},false,location)
	result.restored=saved.values.avatar_path==av.visible_path and saved.values.third_person
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://reports/motion015/native.png")
	var out:=FileAccess.open("res://reports/motion015/native.json",FileAccess.WRITE)
	out.store_string(JSON.stringify(result,"  "))
	out.close()
	print(result)
	host._quit()
