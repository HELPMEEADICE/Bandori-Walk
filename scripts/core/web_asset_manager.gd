extends RefCounted
## Browser owns the network, IDB and MEMFS. Main-thread polling avoids wasm thread waits.
static var bridge
static func host():
	if bridge==null and OS.has_feature("web"):
		bridge=Engine.get_singleton("JavaScriptBridge").get_interface("bw")
	return bridge

static func fetch(tree:SceneTree,key:String,priority:int=1)->bool:
	var js=host()
	if not js:return false
	js.request(key,priority)
	while int(js.status(key))==0:await tree.process_frame
	if int(js.status(key))<0:
		js.drop(key)
		return false
	return true

static func unpack(folder:String)->Dictionary:
	var raw:=FileAccess.get_file_as_bytes(folder+"world.bw").decompress_dynamic(67108864,FileAccess.COMPRESSION_DEFLATE)
	var data=JSON.parse_string(raw.get_string_from_utf8())
	if not data is Dictionary or data.get("schema")!=3:return {}
	var roof:=FileAccess.get_file_as_bytes(folder+"rain.bw")
	if roof.size()!=int(data.roof.bytes):return {}
	return {"source":data,"roof":roof}
