extends "res://tools/validation/avatar015.gd"
## Isolated file callback and save/reload test. Does not show a file dialog.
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
	expect(av.picker.use_native_dialog and av.picker.file_selected.is_connected(av._choose),"native_requested_and_connected")
	var selected:=ProjectSettings.globalize_path(SRC+"HairSample_Female.vrm")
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
	close_suite()
