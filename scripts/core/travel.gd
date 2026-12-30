extends RefCounted
## Verified walking destinations are rebuilt with the current capsule and live door state.
const Geo=preload("res://scripts/world/geometry.gd")
var host:Node
var actor:CharacterBody3D
var places:Array=[]
var dropped:Array=[]
var buildings:Array=[]
var previous:Dictionary={}
var school:=""

func setup(game:Node) -> void:
	host=game
	actor=host.player

func prepare(campus:Node3D) -> bool:
	school=campus.school.to_upper()
	previous.clear()
	places.clear()
	dropped.clear()
	buildings.clear()
	for room in campus.data.rooms:
		if room[0]!="" and not room[0] in buildings:buildings.append(room[0])
	buildings.sort()
	if not host.preferences.bookmarks.has(school):host.preferences.bookmarks[school]=[]
	var feet=actor.standing_point(campus.gate.position,.55,1.15)
	if feet==null:feet=actor.nearby(campus.gate.position,.7,1.15)
	if feet==null:
		push_error("Gate obstructed: "+school)
		return false
	actor.gate=feet
	actor.change_mode(0)
	host.settings.player_mode=0
	actor.warp(feet,0.,campus.gate.rotation.x)
	for location in campus.data.places:
		var pos=actor.nearby(Geo.v(location.point),.78,.89)
		if location.id=="gate":pos=feet
		if pos==null:
			dropped.append(location.id)
			continue
		var place:Dictionary=location.duplicate()
		place.p=pos
		place.yaw=deg_to_rad(float(location.yaw))
		place.pitch=deg_to_rad(float(location.pitch))
		places.append(place)
	print("LOCATIONS ",school," spawned=",feet," verified=",places.size()," rejected=",dropped)
	return true

func bookmarks() -> Array:
	return host.preferences.bookmarks.get(school,[])

func here() -> Dictionary:
	if host.photo.enabled:
		var cam:Camera3D=host.photo.eye
		return {"p":cam.global_position,"yaw":cam.rotation.y,"pitch":cam.rotation.x,"photo":true}
	return {"p":actor.position,"yaw":actor.rotation.y,"pitch":actor.view_pitch.rotation.x,"photo":false}

func move(entry:Dictionary) -> bool:
	if entry.is_empty():return false
	var pos:Vector3=entry.p
	if not pos.is_finite() or pos.abs().x>500. or pos.abs().z>520. or pos.y< -10. or pos.y>300.:return false
	var old:=here()
	if entry.get("photo",false):
		host.set_value("free_camera",true)
		host.photo.eye.global_transform=Transform3D(Basis.from_euler(Vector3(entry.pitch,entry.yaw,0.)),pos)
	else:
		var feet=actor.nearby(pos,.62,1.25)
		if feet==null:return false
		host.set_value("free_camera",false)
		host.set_value("player_mode",0)
		actor.warp(feet,entry.get("yaw",actor.rotation.y),entry.get("pitch",actor.view_pitch.rotation.x))
	previous=old
	return true

func ready_to_move(entry:Dictionary)->bool:
	if entry.is_empty():return false
	var campus:Node3D=host.manager.current
	if not is_instance_valid(campus) or host.manager.loading:return false
	if campus.stream and not await campus.stream.reserve(entry.p):return false
	return is_instance_valid(campus) and campus==host.manager.current and not host.manager.loading

func command(id:String,arg:Variant) -> void:
	var marks:=bookmarks()
	if id=="save_bookmark":
		var item:=here()
		item.id="%d_%d" % [int(Time.get_unix_time_from_system()),Time.get_ticks_usec()]
		item.name=str(arg).strip_edges().left(72)
		if item.name.is_empty():item.name=Time.get_time_string_from_system()
		marks.append(item)
		host.preferences.mark()
		host.overlay.toast("MSG_BOOKMARK_SAVED")
		return
	if id=="delete_bookmark" or id=="rename_bookmark":
		for b in marks:
			if b.id==(arg.id if id=="rename_bookmark" else arg):
				if id=="delete_bookmark":marks.erase(b)
				elif not str(arg.name).strip_edges().is_empty():b.name=str(arg.name).strip_edges().left(72)
				host.preferences.mark()
				return
		return
	var entry:Dictionary={}
	match id:
		"back":entry=previous
		"coordinates":
			if arg is Vector3:entry={"p":arg}
		"goto_bookmark","teleport":
			for place in (places if id=="teleport" else marks):
				if place.id==arg:
					entry=place
					break
	var ok:bool=await ready_to_move(entry)
	if ok:ok=move(entry)
	host.overlay.toast("MSG_TELEPORTED" if ok else "MSG_UNSAFE")
