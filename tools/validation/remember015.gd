extends "res://tools/validation/avatar015.gd"
## File callback and save/reload regression. Optionally pass --qa-vrm=<absolute path>.
const TEST_SAVE := "res://.work/motion015/test_preferences.cfg"
var tests:Dictionary={}

func expect(ok:bool,label:String)->void:
	tests[label]=ok
	check(ok,label)

func saved_values()->Dictionary:
	var prefs=host.Preferences.new()
	prefs.setup({},true,TEST_SAVE)
	prefs.nodisk=false
	for name in ["avatar_path","third_person","mm_pose","left_shoulder"]:
		prefs.values[name]=host.settings[name]
	prefs.mark()
	prefs.flush()
	var reader=host.Preferences.new()
	reader.setup({},false,TEST_SAVE)
	return reader.values

func start(game:Node)->void:
	host=game
	a=host.player
	av=host.avatar
	await host.manager.finished
	expect(av.model==null and not host.settings.third_person and host.settings.avatar_path=="","empty_on_start")
	expect(av.picker.use_native_dialog == (OS.get_name() != "Windows") and av.picker.file_selected.is_connected(av._choose),"platform_picker_connected")
	var selected:=ProjectSettings.globalize_path(SRC+"HairSample_Female.vrm")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--qa-vrm="):
			selected=arg.trim_prefix("--qa-vrm=")
			break
	var doc:=preload("res://scripts/vrm/vrm_document.gd").new()
	var worker:=Thread.new()
	if worker.start(doc.prepare.bind(selected))==OK:
		while worker.is_alive():await get_tree().process_frame
		expect(worker.wait_to_finish()=="" and doc.state==null and doc.model==null,"worker_only_prepares_bytes")
	else:
		expect(false,"worker_start")
	doc=null
	if OS.get_name()=="Windows" and DisplayServer.get_name()!="headless":
		key(KEY_V)
		await get_tree().process_frame
		expect(av.picker.visible and av.picker.exclusive and not a.input_enabled,"embedded_picker")
		av.picker.hide()
		av.picker.canceled.emit()
		expect(a.input_enabled and not av.model,"cancel_restores_input")
	av.picker.file_selected.emit(selected)
	while av.importer:await get_tree().process_frame
	expect(av.model!=null and av.visible_path==selected and host.settings.third_person,"file_signal")
	if av.model!=null:
		host.set_value("mm_pose",1.43)
		host.set_value("left_shoulder",true)
		var restored:=saved_values()
		expect(restored.avatar_path==selected and restored.third_person,"path_roundtrip")
		expect(is_equal_approx(restored.mm_pose,1.43) and restored.left_shoulder,"controls_roundtrip")
		var original:Node=av.model
		av.picker.file_selected.emit(ProjectSettings.globalize_path(SRC+"nonexistent.vrm"))
		while av.importer:await get_tree().process_frame
		expect(av.model==original and host.settings.avatar_path==selected,"invalid_keeps_previous")
		av.picker.canceled.emit()
		expect(av.model==original and a.input_enabled,"cancel_keeps_previous")
		host.perform("vrm_remove")
		var cleared:=saved_values()
		expect(av.model==null and cleared.avatar_path=="" and not cleared.third_person,"unload_clears_path")
		expect(av.load_avatar(restored.avatar_path) and av.model!=null,"reload_from_path")
		host.perform("vrm_remove")
	var out:=FileAccess.open(OUT+"remember.json",FileAccess.WRITE)
	var record:={"mode":"Godot file_selected signal and ConfigFile roundtrip, no OS picker","checks":tests,"failures":failures}
	out.store_string(JSON.stringify(record,"  "))
	out.close()
	print("REMEMBER_END ",record)
	if failures.is_empty():
		close_suite()
	else:
		get_tree().quit(1)
