extends Node
## CharacterBody3D path following. All travel on the measured route uses the live physics tick.
const Geo=preload("res://scripts/world/geometry.gd")
const EXAMPLES:={
	"hanasakigawa":["01_a","01_b","01_c"],
	"haneoka":["W5-A","S3-C","C2-A","E2-C","Gym_Court","Hall_House"],
	"tsukinomori":["A202","M204","G101","Gazebo"]
}
var host:Node
var walker:CharacterBody3D
var campus:Node3D
var config:Dictionary={}
var report:Dictionary={}
var failures:=0
var active_school:=""
var routes:Dictionary={}
var fast:=false
var step:=1./60.
var ticks:=0
var path_id:=""
var visited:Array=[]
var total_distance:=0.
var peak_eye_step:=0.
var peak_floor_gap:=0.
var peak_cam_accel:=0.
var min_height:=1000.
var max_height:=-1000.
var last_delta:=0.
var lost_support:=0
var activated:Array=[]
var action_mode:=false
var _cooldown:=0

func start(game:Node) -> void:
	host=game
	walker=host.player
	for arg in OS.get_cmdline_user_args():
		var a:=arg.trim_prefix("--").split("=",true,1)
		if a.size()>1:config[a[0]]=a[1]
		else:config[a[0]]=true
	fast=config.has("fast")
	action_mode=config.has("interact")
	host.manager.failed.connect(_fail)
	await host.manager.finished
	host.overlay.visible=false
	step=1./Engine.physics_ticks_per_second
	for key in host.manager.SCHOOLS:
		active_school=key.to_lower()
		if config.has("school") and config.school!=active_school:continue
		if host.travel.school!=key:
			host.manager.request(key)
			await host.manager.finished
		campus=host.manager.current
		routes=JSON.parse_string(FileAccess.get_file_as_string("res://reports/navigation/"+active_school+"_paths.json")).paths
		var requested:Array=EXAMPLES[active_school].duplicate()
		if config.has("paths"):requested=Array(str(config.paths).split(","))
		if config.has("all"):requested=routes.keys()
		var opened:=0
		if not action_mode:
			for id in campus.motion.groups:
				var group:Dictionary=campus.motion.groups[id]
				if group.kind in ["door","gate"] and group.value<.99:
					if campus.motion.set_target(id,1.,true):opened+=1
		for frame in 4:await get_tree().physics_frame
		var data:={"opening_mode":"camera ray + action" if action_mode else "preopened doors","opened_before_start":opened,"fast":fast,"dt":step,"gate":str(walker.gate),"paths":[]}
		report[active_school]=data
		for id in requested:
			path_id=id
			if not routes.has(id):
				push_error("Missing route "+id)
				failures+=1
				continue
			var result:Dictionary=await _route(id)
			data.paths.append(result)
			if not result.pass_:
				failures+=1
				print("BLOCKED ",active_school," ",id," ",result.error)
			else:print("WALKED ",active_school," ",id," steps=",result.steps," metres=",snappedf(result.length_m,.1)," ticks=",ticks)
			_save()
			walker.release_drive()
		campus=null
	_save()
	print("WALK_FINISHED failures=",failures)
	get_tree().quit(1 if failures else 0)

func _fail(id:String) -> void:
	push_error("School missing "+id)
	get_tree().quit(2)

func _save() -> void:
	var file:=FileAccess.open("res://reports/navigation/"+str(config.get("log","walk"))+".json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"  "))
	file.close()

func _route(id:String) -> Dictionary:
	var points:Array=routes[id].duplicate(true)
	if active_school=="hanasakigawa" and id in ["03","04","15"]:
		# Route edition 083 predates CourtTV.Court.Shade.Garden rail seat at (-7.65,-44.55).
		# Go around its south end, between the hedge and post, in both directions.
		var idx:int={"03":22,"04":27,"15":6}[id]
		var east:=[-6.47,0.,-42.52]
		var west:=[-8.96,0.,-42.52]
		points.insert(idx,west if id!="03" else east)
		points.insert(idx,east if id!="03" else west)
	var spawn:=Geo.v(points[0])
	var from_gate:=spawn.distance_to(walker.gate)<2.3
	if active_school=="hanasakigawa" and id in ["01_b","01_c"]:
		points=routes["01_a"]+points
		from_gate=true
	if active_school=="tsukinomori" and from_gate:points.remove_at(0)
	ticks=0
	visited.clear()
	activated.clear()
	total_distance=0.
	peak_eye_step=0.
	peak_cam_accel=0.
	peak_floor_gap=0.
	min_height=1000.
	max_height=-1000.
	last_delta=0.
	lost_support=0
	var first=walker.gate if from_gate else walker.nearby(spawn,.45,.9)
	if first==null:return {"id":id,"pass_":false,"error":"unsafe_start "+str(spawn)}
	walker.warp(first)
	if action_mode and config.has("start-closed"):
		for key in campus.motion.groups:
			var device:Dictionary=campus.motion.groups[key]
			if device.kind in ["door","gate"]:campus.motion.set_target(key,0.,true)
	walker.drive(Vector3.ZERO)
	for i in 3:await get_tree().physics_frame
	_cooldown=0
	var before:int=walker.recovery_count
	var count:int=walker.step_count
	var route:={"id":id,"origin":"gate" if from_gate else "segment","start":str(walker.position),"target":str(points.back()),"count":points.size(),"pass_":false,"error":""}
	var issue:String=await _follow(points,"outbound")
	route.arrived=issue.is_empty()
	if issue.is_empty():
		route.turn_at=str(walker.position)
		route.turn_room=campus.location(walker.position)
		if not config.has("one-way"):
			points.reverse()
			points.append([first.x,first.y,first.z])
			issue=await _follow(points,"inbound")
	route.returned=issue.is_empty() and not config.has("one-way")
	route.end=str(walker.position)
	route.ticks=ticks
	route.steps=walker.step_count-count
	route.recoveries=walker.recovery_count-before
	route.length_m=total_distance
	route.peak_eye_delta=peak_eye_step
	route.peak_delta_change=peak_cam_accel
	route.unsupported_ticks=lost_support
	route.min_y=min_height
	route.max_y=max_height
	route.activated=activated.duplicate()
	route.visited=visited.duplicate()
	route.error=issue
	route.pass_=issue.is_empty() and route.recoveries==0
	return route

func _follow(points:Array,section:String) -> String:
	for i in points.size():
		var goal:=Geo.v(points[i])
		var best:=INF
		var patience:=0
		var tol:=.032 if fast else .016
		while true:
			var direction:=goal-walker.position
			var dy:=direction.y
			direction.y=0
			var d:=direction.length()
			if d<=tol or (patience>24 and d<.071):
				if absf(dy)>.62:return "level mismatch "+str(i)+" "+str(walker.position)+" to "+str(goal)
				break
			if d+.003<best:
				best=d
				patience=0
			patience+=1
			if patience>=55 or ticks>95000:
				return "%s #%d %s to %s distance %.3f dy %.3f %s" % [section,i,walker.position,goal,d,dy,_blockers()]
			var speed:float=host.settings.sprint_speed if fast else host.settings.walk_speed
			var move:=direction.normalized()
			walker.rotation.y=atan2(-move.x,-move.z)
			if action_mode and ticks>=_cooldown:
				_cooldown=ticks+4
				var handled:int=await _use_door(move)
				if handled<0:return "use failed "+str(activated.back())
				if handled>0:
					patience=0
					continue
			walker.drive(move*minf(1.,d/(speed*step)),fast)
			var old:=walker.position
			var last_height:float=walker.view.current.origin.y
			await get_tree().physics_frame
			ticks+=1
			var moved:=old.distance_to(walker.position)
			total_distance+=moved
			if moved>.43:return "unexpected jump "+str(moved)
			min_height=minf(min_height,walker.position.y)
			max_height=maxf(max_height,walker.position.y)
			var change:float=walker.view.current.origin.y-last_height
			peak_eye_step=maxf(peak_eye_step,absf(change))
			peak_cam_accel=maxf(peak_cam_accel,absf(change-last_delta))
			last_delta=change
			if not walker.is_on_floor():lost_support+=1
			if ticks%24==0:
				var room:="/".join(campus.location(walker.position))
				if room!="—/—/—" and not room in visited:visited.append(room)
			if config.has("trace") and (absf(goal.y-walker.position.y)>.18 or patience>3) and ticks%8==0:print("TRACE ",i," ",walker.position," ",walker.velocity," on ",walker.is_on_floor()," ",_blockers())
	walker.drive(Vector3.ZERO)
	for i in 6:await get_tree().physics_frame
	return ""

func _use_door(move:Vector3) -> int:
	var origin:Vector3=walker.camera.global_position
	var hit:Dictionary={}
	var sideways:=move.cross(Vector3.UP)
	for bias in [0.,.16,-.16,.30,-.30]:
		for angle in [0.,-.34,-.64]:
			var found:Dictionary=campus.motion.cast(origin,(move+sideways*bias+Vector3.UP*angle).normalized())
			if found.get("key")=="ACTION_OPEN_DOOR" and not found.get("moving",false):
				hit=found
				break
		if not hit.is_empty():break
	if hit.is_empty():return 0
	walker.drive(Vector3.ZERO)
	var g:Dictionary=campus.motion.groups[hit.id]
	if g.parts[0].spec.mode=="swing" and hit.distance<1.48:
		# Leave room for the door to open towards us, as when using the keyboard.
		var retreat:=origin
		for i in 33:
			var obstructed:=false
			for part in g.parts:
				for turn in range(1,17):
					if campus.motion._blocked(part,campus.motion.Kinematics.transform(part,turn/16.)):
						obstructed=true
						break
			if not obstructed:break
			walker.drive(-move)
			await get_tree().physics_frame
			ticks+=1
			if walker.camera.global_position.distance_to(retreat)>.62:break
		walker.drive(Vector3.ZERO)
		origin=walker.camera.global_position
		var locked:Dictionary=campus.motion.cast(origin,(hit.hit-origin).normalized())
		if locked.get("id")==hit.id:hit=locked
	var aim:Vector3=(hit.hit-origin).normalized()
	walker.rotation.y=atan2(-aim.x,-aim.z)
	walker.view_pitch.rotation.x=asin(aim.y)
	var evt:=InputEventKey.new()
	evt.keycode=KEY_E
	evt.physical_keycode=KEY_E
	evt.pressed=true
	Input.parse_input_event(evt)
	Input.flush_buffered_events()
	var release:=evt.duplicate() as InputEventKey
	release.pressed=false
	Input.parse_input_event(release)
	Input.flush_buffered_events()
	for i in range(120):
		await get_tree().physics_frame
		ticks+=1
		if i>2 and not campus.motion.moving.has(hit.id):break
	activated.append({"id":hit.id,"verb":hit.key,"distance":hit.distance,"opened":g.value,"blocked":g.blocked,"feet":str(walker.position)})
	walker.view_pitch.rotation.x=0.
	return 1 if g.value>.97 else -1

func _blockers() -> String:
	var out:=[]
	for i in walker.get_slide_collision_count():
		var hit:=walker.get_slide_collision(i)
		for j in hit.get_collision_count():
			var rid:=hit.get_collider_rid(j)
			var k:=hit.get_collider_shape_index(j)
			if campus.shapes_per_body.has(rid):
				var index:int=campus.shapes_per_body[rid][k]
				var box:Array=campus.data.static[index]
				out.append([index,box[2],str(campus.matrices[index].origin),str(campus.sizes[index]),str(hit.get_normal(j))])
			elif campus.motion.bodies.has(rid):out.append([campus.motion.bodies[rid],hit.get_normal(j)])
			else:out.append([str(hit.get_collider(j)),str(hit.get_normal(j))])
	return str(out)
