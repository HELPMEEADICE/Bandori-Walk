extends Node
const PlatformIO=preload("res://scripts/core/platform_io.gd")
const Web=preload("res://scripts/core/web_asset_manager.gd")
## Keep at most one resident campus. Requests collapse to the most recent destination.
const Campus=preload("res://scripts/world/campus.gd")
const SCHOOLS:=["HANASAKIGAWA","HANEOKA","TSUKINOMORI"]
signal finished(school:String)
signal failed(school:String)
signal progress(school:String,value:float)
var current: Node3D
var actor:CharacterBody3D
var atmosphere:Node
var host:Node
var loading:=false
var queued:=""
var target:=""
var flags:Dictionary={}
var history:Array=[]
var retry_events:Array=[]
var _worker:Thread
var _requests:Array[String]=[]
var _checkpoint:=0
var _last_value:=-1.0
var _test_no_render:=false

func setup(game:Node, player:CharacterBody3D, env:Node) -> void:
	host=game
	actor=player
	atmosphere=env
	process_mode=Node.PROCESS_MODE_ALWAYS
	_test_no_render=DisplayServer.get_name()=="headless"

func request(school:String, reload_:bool=false) -> void:
	var key:=school.to_upper()
	if key not in SCHOOLS:return
	if loading:
		queued=key
		return
	if is_instance_valid(current) and current.school==key.to_lower() and not reload_:
		host.return_gate()
		return
	loading=true
	target=key
	_last_value=-1.
	host.begin_trip(key)
	_run(key)

func _decode(school:String, minimal:bool) -> Dictionary:
	var folder:="res://assets/schools/"+school+"/"
	if OS.has_feature("web"):return Web.unpack(folder)
	var buf:=PlatformIO.read_asset(folder+"campus.bw")
	if buf.is_empty():return {}
	var raw:=buf.decompress_dynamic(67108864,FileAccess.COMPRESSION_DEFLATE)
	if raw.is_empty():return {}
	var data=JSON.parse_string(raw.get_string_from_utf8())
	if not data is Dictionary or data.get("schema")!=3 or data.get("school")!=school:return {}
	var roof:=PackedByteArray()
	if minimal and FileAccess.file_exists(folder+"stream.bw"):
		var info=JSON.parse_string(PlatformIO.read_asset(folder+"stream.bw").decompress_dynamic(67108864,FileAccess.COMPRESSION_DEFLATE).get_string_from_utf8())
		if info is Dictionary and info.get("source")==FileAccess.get_sha256(folder+"campus.bw"):
			data.banks=info.banks
			for page in info.pages:data.banks.append(page.path)
	if not minimal:
		roof=PlatformIO.read_asset(folder+"rain.bw")
		if roof.size()!=int(data.roof.bytes):return {}
		var cache:=folder+"stream.bw"
		if FileAccess.file_exists(cache) and not "--legacy-banks" in OS.get_cmdline_user_args():
			var packed:=PlatformIO.read_asset(cache).decompress_dynamic(67108864,FileAccess.COMPRESSION_DEFLATE)
			var atlas=JSON.parse_string(packed.get_string_from_utf8())
			if atlas is Dictionary and atlas.get("source")==FileAccess.get_sha256(folder+"campus.bw"):
				data.draws=atlas.draws
				data.banks=atlas.banks
				data.pages=atlas.pages
				data.stats=atlas.stats
				data.leaves=atlas.leaves
			else:push_warning("Stale stream manifest for "+school)
		var path:=folder+"visibility.bw"
		if FileAccess.file_exists(path):
			var walls:=PlatformIO.read_asset(path)
			if not walls.is_empty() and walls.size()%36==0:
				data.wall_vertices=walls.to_vector3_array()
				data.wall_indices=PackedInt32Array(range(data.wall_vertices.size()))
	# A patch is valid only for the precise page layout that was scanned.
	var patch:=folder+"depth.bw"
	if data.has("pages") and FileAccess.file_exists(patch) and not "--baseline016" in OS.get_cmdline_user_args():
		var info=JSON.parse_string(FileAccess.get_file_as_string(patch))
		if info is Dictionary and info.get("paths") is Dictionary and info.get("source")==FileAccess.get_sha256(folder+"stream.bw") and info.paths.values().all(func(p):return ResourceLoader.exists(p)):
			for i in data.banks.size():
				data.banks[i]=info.paths.get(data.banks[i],data.banks[i])
			for page in data.pages:
				page.path=info.paths.get(page.path,page.path)
		else:push_warning("Skipped stale depth patch "+school)
	var path:=folder+"windows019.bw"
	if FileAccess.file_exists(path):
		var extra=JSON.parse_string(FileAccess.get_file_as_string(path))
		if extra.source==FileAccess.get_sha256(folder+"campus.bw"):
			var pins:Dictionary={}
			for key in extra.moving:
				var device:Dictionary=extra.moving[key]
				var slot:=int(device.slot)
				if not pins.has(slot):pins[slot]=[]
				pins[slot].append(device)
			data.moving.merge(extra.moving)
			if not minimal and not pins.is_empty():
				if data.has("pages"):
					for row in data.draws:_tag_window(row,pins)
					data.pinned=[]
					for page in data.pages:
						for row in page.rows.duplicate():
							if _tag_window(row,pins):
								data.pinned.append([page.path,row])
								page.rows.erase(row)
					data.pages=data.pages.filter(func(page):return not page.rows.is_empty())
				else:
					for slot in pins:_tag_window([slot,data.draws[slot]],pins)
		else:push_warning("Stale aperture bindings "+school)
	var panel:=folder+"electric010.bw"
	if FileAccess.file_exists(panel):
		var wiring:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(panel))
		if wiring.source!=FileAccess.get_sha256(folder+"campus.bw"):
			push_error("Stale lighting database "+school)
			return {}
		data.rooms=wiring.rooms
		data.lights=wiring.lights
		data.moving.merge(wiring.moving)
		for key in wiring.bindings:data.moving[key].group=wiring.bindings[key]
	return {"source":data,"roof":roof}

func _tag_window(row:Array,pins:Dictionary)->bool:
	var slot:=int(row[0])
	if not pins.has(slot):return false
	for device in pins[slot]:
		row[1][4][int(device.member)][0]=device.group
	return true

func _update(value:float) -> void:
	if value-_last_value>.004 or value==1.:
		_last_value=value
		progress.emit(target,value)

func _yield_now() -> bool:
	if Time.get_ticks_usec()-_checkpoint>14500:
		_checkpoint=Time.get_ticks_usec()
		return true
	return false

func _run(key:String) -> void:
	var school:=key.to_lower()
	var start:=Time.get_ticks_msec()
	var failed_before:bool=false
	_update(.01)
	var minimal:=_test_no_render
	var info:Dictionary
	if OS.has_feature("web"):
		if not await Web.fetch(get_tree(),school):
			Web.host().leave(school)
			_fail(key)
			return
	if PlatformIO.threaded():
		_worker=Thread.new()
		if _worker.start(_decode.bind(school,minimal))!=OK:
			_worker=null
			_fail(key)
			return
		await get_tree().process_frame
		while _worker.is_alive():await get_tree().process_frame
		info=_worker.wait_to_finish()
		_worker=null
	else:
		info=_decode(school,minimal)
		await get_tree().process_frame
	if info.is_empty():
		_fail(key)
		return
	for path in info.source.banks:
		if not ResourceLoader.exists(path):
			_fail(key)
			return
	var previous:=current
	if is_instance_valid(previous):
		var previous_id:String=previous.school
		host.before_unload(previous)
		current=null
		previous.queue_free()
		await get_tree().process_frame
		await get_tree().physics_frame
		atmosphere.clear_campus()
		if OS.has_feature("web") and previous_id!=school:Web.host().leave(previous_id)
		await get_tree().process_frame
	_update(.08)
	var campus:=Campus.new()
	campus.process_mode=Node.PROCESS_MODE_PAUSABLE
	add_child(campus)
	campus.configure(school,info.source,info.roof)
	info.clear()
	current=campus
	var t_decode:=Time.get_ticks_msec()-start
	if not minimal:
		atmosphere.queue_campus(school)
		var incoming:Array=campus.data.banks
		var next:=0
		var received:=0
		while received<incoming.size():
			if not PlatformIO.threaded():
				if not campus.append_bank(PlatformIO.bank(incoming[received])):
					failed_before=true
					break
				if OS.has_feature("web"):Web.host().drop(str(incoming[received]).trim_prefix("res://"))
				received+=1
				_update(.08+.45*received/incoming.size())
				await get_tree().process_frame
				continue
			while next<incoming.size() and _requests.size()<PlatformIO.readers():
				var incoming_path:String=incoming[next]
				# Keep the shared script identity. Only the bank and its subresources
				# are uncached; deep-ignore can race the same external GDScript.
				var code:=ResourceLoader.load_threaded_request(incoming_path,"",false,ResourceLoader.CACHE_MODE_IGNORE)
				if code!=OK:
					if not _requests.is_empty():break
					if not _retry_bank(campus,incoming_path,"request "+str(code)):
						failed_before=true
						break
					next+=1
					received+=1
					continue
				_requests.append(incoming_path)
				next+=1
			if failed_before:break
			if _requests.is_empty():continue
			var path:String=_requests.front()
			var s:=ResourceLoader.load_threaded_get_status(path)
			if s==ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				await get_tree().process_frame
				continue
			var res:=ResourceLoader.load_threaded_get(path)
			_requests.pop_front()
			if s!=ResourceLoader.THREAD_LOAD_LOADED or res==null or not campus.append_bank(res):
				var desc:="status %d, expected base %d" % [s,campus.bank_meshes.size()]
				if res!=null:desc+=" / "+str(res.get("base_index"))+" script="+str(res.get_script())
				if not _retry_bank(campus,path,desc):
					failed_before=true
					break
			received+=1
			_update(.08+.45*received/incoming.size())
		if failed_before:
			_abort_current(key)
			return
		while atmosphere.campus_progress()<.999:
			await get_tree().process_frame
	var t_geometry:=Time.get_ticks_msec()-start
	if minimal:
		var no_materials:Array[Dictionary]=[]
		atmosphere.lamps.set_campus(school,campus.data.lights,no_materials)
	if not minimal:
		atmosphere.set_campus(school,campus.data.lights,campus.roof_map)
		atmosphere.library.floor_lights.prepare(campus.data,atmosphere.lamps)
		if not campus.bind_materials(atmosphere):
			_abort_current(key)
			return
	_checkpoint=Time.get_ticks_usec()
	if not minimal:
		var size:int=campus.data.draws.size()
		for i in size:
			campus.add_draw(i)
			if (i%64)==0 and _yield_now():
				_update(.54+.17*i/size)
				await get_tree().process_frame
		campus.finish_render()
	var t_draw:=Time.get_ticks_msec()-start
	var num:int=campus.data.static.size()
	for i in num:
		campus.add_static(i)
		if i%128==0 and _yield_now():
			_update(.72+.11*i/num)
			await get_tree().process_frame
	campus.finish_collision()
	_update(.84)
	await get_tree().process_frame
	campus.add_lifts(actor)
	_update(.87)
	await host.mount_interactions(campus,flags.get(school,{}))
	if OS.has_feature("web"):
		Web.host().drop(school+"/rain")
		Web.host().drop(school)
	atmosphere.lamps.connect_devices(campus)
	_update(.94)
	if campus.stream:
		campus.apply_distance(host.settings.view_distance,host.settings.vegetation,host.settings.occlusion,host.settings.lod_bias)
		await campus.stream.prime(campus.gate.position)
	campus.visible=true
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not host.commit_trip(campus):
		_abort_current(key)
		return
	atmosphere.refresh_scene()
	if campus.stream:
		await atmosphere.rain.warm_up()
		campus.stream.set_process(true)
	if OS.has_feature("web"):Web.host().detail(school)
	_update(.99)
	await get_tree().process_frame
	campus.load_ms=Time.get_ticks_msec()-start
	var stats:={"id":key,"ms":campus.load_ms,"decode":t_decode,"geometry":t_geometry,"draw":t_draw,"meshes":campus.mesh_count,"objects":campus.object_count,"surfaces":campus.surfaces,"static":num,"room_count":campus.data.rooms.size()}
	history.append(stats)
	if history.size()>120:history.pop_front()
	print("CAMPUS_READY ",JSON.stringify(stats))
	_update(1.)
	loading=false
	finished.emit(key)
	_continue_load()

func _retry_bank(campus:Node3D,path:String,reason:String) -> bool:
	var res:=PlatformIO.bank(path)
	var ok:bool=res!=null and campus.append_bank(res)
	var event:={"path":path,"reason":reason,"recovered":ok}
	retry_events.append(event)
	if retry_events.size()>40:retry_events.pop_front()
	print("BANK_RETRY ",JSON.stringify(event))
	return ok

func _drain() -> void:
	if _worker!=null and _worker.is_started():_worker.wait_to_finish()
	_worker=null
	for path in _requests:ResourceLoader.load_threaded_get(path)
	_requests.clear()

func _abort_current(key:String) -> void:
	_drain()
	if is_instance_valid(current):
		current.queue_free()
		current=null
	atmosphere.clear_campus()
	_fail(key)

func _fail(key:String) -> void:
	push_warning("Could not load "+key)
	loading=false
	failed.emit(key)
	_continue_load()

func _continue_load() -> void:
	if not queued.is_empty():
		var wanted:=queued
		queued=""
		if is_instance_valid(current) and current.school==wanted.to_lower():return
		request.call_deferred(wanted)

func _exit_tree() -> void:
	_drain()
