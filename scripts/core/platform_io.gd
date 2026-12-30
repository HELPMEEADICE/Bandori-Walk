extends RefCounted
## Boundary for local files, optional host sensors and single-threaded exports.
const PREFERENCES:="user://preferences.cfg"
const MEMORY_VRM:="user://session.vrm"

static func threaded()->bool:
	# Web downloads are asynchronous. ResourceLoader must only see fully
	# mounted MEMFS files, even when the engine has a pthread worker pool.
	return not OS.has_feature("web")

static func readers()->int:
	if not threaded():return 1
	return 2 if OS.has_feature("mobile") else 4

static func touch_available()->bool:
	return DisplayServer.is_touchscreen_available()

static func hot()->bool:
	# Optional host adapter. No dependency on an Android or Apple plugin.
	if not Engine.has_singleton("WalkThermal"):return false
	var bridge:=Engine.get_singleton("WalkThermal")
	return bridge.has_method("is_hot") and bool(bridge.call("is_hot"))

static func read_asset(path:String)->PackedByteArray:
	if not path.begins_with("res://"):return PackedByteArray()
	return FileAccess.get_file_as_bytes(path)

static func bank(path:String)->Resource:
	return ResourceLoader.load(path,"",ResourceLoader.CACHE_MODE_IGNORE)

static func commit(file:ConfigFile,path:String)->Error:
	var err:=file.save(path+".tmp")
	if err!=OK:return err
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(path+".tmp"),ProjectSettings.globalize_path(path))

static func vrm_source(path:String)->bool:
	return path.get_extension().to_lower()=="vrm" and not path.begins_with("res://") and (path.is_absolute_path() or path.begins_with("content://"))

static func native_picker()->bool:
	return DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE) and not OS.has_feature("windows")
