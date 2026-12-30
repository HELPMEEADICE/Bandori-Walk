extends "res://scripts/world/detail_stream.gd"
## A page is a set of draws, local static bodies and/or source actuators.
## Only the compact index survives eviction. All temporary files are unlinked.
var js
var grid:Dictionary={}
var small:bool
var budget:int
var staging:=0
var promotions:=0
var demotions:=0
var restored:=0
var loaded:=0
var _epoch:=0
var _pinset:Dictionary={}
var _hot_until:=0
var _seen:Dictionary={}
var _start:=true
var _sweep:=0
var _needed:Dictionary={}
var _facing:=Vector3.FORWARD
var _ranges:Dictionary
var _near:Dictionary
var _warm:Dictionary

func setup(owner_node:Node3D,list:Array)->void:
	super.setup(owner_node,list)
	js=Web.host()
	small=js.small
	budget=(42 if small else 66)*1048576
	_ranges={"shell":48.,"room":17.,"finish":12.,"fixture":12.,"physics":14.,"shadow":22.,"sign":33.,"canopy":27.}
	_near={"shell":12.,"room":7.,"finish":9.,"canopy":9.}
	_warm={"shell":28.,"room":11.,"finish":5.,"fixture":6.,"physics":8.,"shadow":10.,"sign":24.,"canopy":9.}
	for p in pages:
		p.half=Geo.v(p.half)
		p.room=int(p.room)
		p.bytes=int(p.bytes)
		p.epoch=-1
		p.retry=0
		p.loaded=""
		p.wish=""
		if p.room>=0:
			var label:Array=campus.data.rooms[p.room]
			p.block=label[0]
			p.floor_id=label[1]
			p.room_name=label[2]
		var a:Vector3=p.center-p.half
		var b:Vector3=p.center+p.half
		for x in range(floori(a.x/16.),floori(b.x/16.)+1):
			for z in range(floori(a.z/16.),floori(b.z/16.)+1):
				grid.get_or_add(Vector2i(x,z),[]).append(p)

func _gap(p:Dictionary,eye:Vector3)->float:
	var dif:Vector3=((p.center-eye).abs()-p.half).max(Vector3.ZERO)
	if p.kind in ["fixture","physics","room","finish"]:dif.y*=2.9
	return dif.length()

func _pass(eye:Vector3,lead:Vector3,first:bool,pin:bool)->void:
	var radius:=2 if first or pin else 5
	var origin:=Vector2i(floori(eye.x/16.),floori(eye.z/16.))
	_sweep+=1
	var room:Array=campus.location(eye-Vector3.UP*(0. if first or pin else 1.5))
	for x in range(origin.x-radius,origin.x+radius+1):
		for z in range(origin.y-radius,origin.y+radius+1):
			for p in grid.get(Vector2i(x,z),[]):
				if p.get("sweep",-1)==_sweep:continue
				p.sweep=_sweep
				var gap:=minf(_gap(p,eye),_gap(p,eye+lead))
				var safety:bool=p.kind in ["physics","fixture"]
				var reach:float=_warm[p.kind] if first or pin else _ranges[p.kind]
				var dir:Vector3=p.center-eye
				var back:bool=dir.dot(_facing)<-float(p.radius)
				if small and not safety:reach*=.82
				# Thin exterior fronts and painted banners remain legible from outside.
				var front:bool=p.kind in ["finish","room"] and minf(p.half.x,p.half.z)<.36 and p.half.y>1. and not back
				if front and not pin:
					gap=((dir.abs()-p.half).max(Vector3.ZERO)).length()
					reach=maxf(reach,31.)
				var same:bool=p.room>=0 and p.block==room[0] and p.floor_id==room[1]
				var inside:bool=same and p.room_name==room[2]
				if not front and not pin and not safety and p.kind=="finish" and not same:reach*=.75
				if back and not safety and not pin:reach*=.52
				if pressure and not safety and not pin:reach*=.80
				if gap>reach:continue
				if not front and p.kind=="room" and gap>10. and absf(dir.y)>3.8+float(p.half.y):continue
				var full:bool=not p.has("preview") or (front and p.bytes<700000)
				if not full and (not first or (gap<7. and p.kind in ["finish","room"])):
					var limit:float=_near.get(p.kind,0.)
					if small:limit*=.65
					if p.loaded==p.path:limit+=2.
					full=gap<limit and not pressure and int(p.bytes)<(4500000 if small else 10000000)
				var desired:String=p.path if full else p.preview
				var score:=gap+(-100. if safety else -10. if p.kind=="shell" else 0.)+(10. if back else 0.)
				if inside:score-=5.
				elif same:score-=1.
				if pin:
					score-=120.
					_pinset[p.path]=p
				if p.epoch==_epoch and score>p.score:continue
				p.wish=desired
				p.epoch=_epoch
				p.refs=1
				p.touch=Time.get_ticks_msec()
				p.gap=gap
				p.score=score
				_needed[p.path]=p

func _plan(at:Vector3,velocity:Vector3,forward:Vector3,initial:bool)->void:
	_epoch+=1
	_facing=forward
	_needed.clear()
	_pinset.clear()
	wanted.clear()
	var now:=Time.get_ticks_msec()
	var gpu:=Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)
	if memory_low or used>budget or gpu>(310 if small else 480)*1048576 or js.tight:
		_hot_until=now+3500
	pressure=now<_hot_until
	_pass(at,velocity.limit_length(10.)*.7,initial,false)
	if _destination.is_finite():_pass(_destination,Vector3.ZERO,false,true)
	if seat_lock.is_finite():_pass(seat_lock,Vector3.ZERO,false,true)
	var player=campus.motion.player
	if not initial and player and player.global_position.distance_squared_to(at)>16.:
		_pass(player.global_position,Vector3.ZERO,false,true)
	var cold:=[]
	for p in active.values():
		if p.epoch!=_epoch:
			p.refs=0
			if p.has("next") or pending.has(p.path):continue
			if now-p.touch>(150 if pressure else 1100):cold.append(p)
		elif p.loaded==p.path and p.has("preview") and p.wish!=p.loaded and now-p.get("promoted_at",0)<2400 and not pressure:
			p.wish=p.loaded
	cold.sort_custom(func(a,b):return a.touch<b.touch)
	for i in mini(cold.size(),24 if pressure else 11):_release(cold[i])
	for p in _needed.values():
		if p.loaded==p.wish or now<p.retry or pending.has(p.path) or p.has("next"):continue
		if p.loaded!="" and p.wish==p.path:p.score+=35.
		wanted.append(p)
	wanted.sort_custom(func(a,b):return a.score<b.score)

func reserve(point:Vector3)->bool:
	if not point.is_finite():return false
	_ticket+=1
	var ticket:=_ticket
	_destination=point
	var start:=Time.get_ticks_msec()
	_timer=0.
	var ok:=false
	while Time.get_ticks_msec()-start<30000:
		await get_tree().process_frame
		if ticket!=_ticket or not is_inside_tree():return false
		if _timer<=0.:continue
		ok=true
		for p in _pinset.values():
			if p.loaded=="":
				ok=false
				break
		if ok:break
	_destination=Vector3.INF
	_timer=0.
	return ok

func prime(at:Vector3)->void:
	_last=at
	_plan(at,Vector3.ZERO,Vector3.FORWARD,true)
	while not wanted.is_empty() or not pending.is_empty() or not building.is_empty():
		_run(5200)
		await get_tree().process_frame
	_start=false

func _process(dt:float)->void:
	var cam:=get_viewport().get_camera_3d()
	if not cam or not campus.visible:return
	var at:=cam.global_position
	_timer-=dt
	_elapsed+=dt
	if _timer<=0. or at.distance_squared_to(_last)>9. or _facing.dot(-cam.global_basis.z)<.76:
		var v:=(at-_last)/maxf(_elapsed,.001)
		if v.length_squared()>1600.:v=Vector3.ZERO
		_last=at
		_timer=.23 if v.length_squared()>.05 or not _destination.is_finite() else .13
		if v.length_squared()<.05 and not _destination.is_finite():_timer=.55
		_elapsed=0.
		_plan(at,v,-cam.global_basis.z,false)
		js.residency(active.size(),used,staging,loaded,evicted,promotions,demotions,restored,failures,campus.motion.groups.size(),campus.shapes_per_body.size())
	_run(1450 if not small else 950)

func _request()->void:
	while not wanted.is_empty() and pending.size()+building.size()<(3 if small else 6):
		var p:Dictionary=wanted.pop_front()
		if pending.has(p.path) or p.has("next") or p.wish==p.loaded:continue
		var bytes:=int(p.bytes if p.path==p.wish else p.coarse_bytes)
		if staging>0 and staging+bytes>(5 if small else 12)*1048576:
			wanted.push_front(p)
			break
		if p.kind not in ["fixture","physics"] and not _start and not _destination.is_finite():
			if used+staging+bytes>budget and (p.loaded!="" or p.gap>10.) and p.wish==p.path:continue
		p.target=p.wish
		p.reserved=bytes
		staging+=bytes
		p.stage=1
		js.request(p.target.trim_prefix("res://"),p.score)
		pending[p.path]=p

func _run(budget_us:int)->void:
	var start:=Time.get_ticks_usec()
	_request()
	for key in pending.keys():
		var p:Dictionary=pending[key]
		var token:String=p.target.trim_prefix("res://")
		var status:=int(js.status(token))
		var cancel:bool=p.epoch!=_epoch or p.target!=p.wish
		if cancel or status<0:
			js.drop(token)
			pending.erase(key)
			staging-=p.reserved
			p.stage=0 if p.loaded=="" else 3
			if status<0:_failed(p)
			continue
		if status==0:continue
		if Time.get_ticks_usec()-start>budget_us:break
		pending.erase(key)
		var meta=JSON.parse_string(FileAccess.get_file_as_string(p.target+".rows"))
		var bank=PlatformIO.bank(p.target) if meta and not meta.rows.is_empty() else null
		js.drop(token)
		if not meta or (not meta.rows.is_empty() and not bank is Bank):
			staging-=p.reserved
			_failed(p)
			continue
		var root:=Node3D.new()
		root.visible=false
		add_child(root)
		p.next={"root":root,"meta":meta,"bank":bank,"instances":[],"labels":[]}
		p.stage=2
		building.append(p)
	while not building.is_empty() and Time.get_ticks_usec()-start<budget_us:
		var p:Dictionary=building.front()
		var n:Dictionary=p.next
		var rows:Array=n.meta.rows
		if n.instances.size()<rows.size():
			var row:Array=rows[n.instances.size()]
			var g:Array=row[1]
			var mesh:ArrayMesh=n.bank.meshes[int(g[0])]
			if int(row[0])<0:
				var caster:=MeshInstance3D.new()
				caster.mesh=mesh
				caster.material_override=campus.proxy_material
				caster.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				n.root.add_child(caster)
				n.instances.append([caster,0.,0.,0])
			else:
				for i in g[1].size():mesh.surface_set_material(i,campus.all_materials[int(g[1][i])])
				var pair:Array=campus.make_draw(int(row[0]),g,mesh,n.root)
				campus.set_range(pair,int(g[2]))
				n.instances.append(pair)
				for member in g[4]:
					if member[0]!="":n.labels.append(member[0])
			continue
		_commit(p,n)
		building.pop_front()
	last_cost=Time.get_ticks_usec()-start

func _commit(p:Dictionary,n:Dictionary)->void:
	if p.loaded!="":
		if p.target==p.path:promotions+=1
		else:demotions+=1
		_release(p,false)
	elif _seen.has(p.path):restored+=1
	_seen[p.path]=true
	loaded+=1
	p.loaded=p.target
	p.promoted_at=Time.get_ticks_msec()
	p.cost=p.reserved
	used+=p.cost
	staging-=p.reserved
	p.instances=n.instances
	p.root=n.root
	p.labels=n.labels
	p.ids=n.meta.moving.keys()
	p.bodies={}
	p.sources={}
	# Only the page owns these non-structural colliders.
	for row in n.meta.boxes:
		var layer:=int(row[4])
		if not p.bodies.has(layer):
			var b:=PhysicsServer3D.body_create()
			p.bodies[layer]=b
			PhysicsServer3D.body_set_mode(b,PhysicsServer3D.BODY_MODE_STATIC)
			PhysicsServer3D.body_set_collision_layer(b,layer)
			PhysicsServer3D.body_set_collision_mask(b,2)
			PhysicsServer3D.body_attach_object_instance_id(b,campus.get_instance_id())
			campus.shapes_per_body[b]=[]
		var rid:RID=p.bodies[layer]
		var xform:=Geo.xf(row[0])
		PhysicsServer3D.body_add_shape(rid,campus.shape(Geo.v(row[1])).get_rid(),xform)
		campus.seats.bind_body(row[5],rid,campus.shapes_per_body[rid].size(),xform)
		campus.shapes_per_body[rid].append(row)
		p.sources[row[5]]=true
	for rid in p.bodies.values():PhysicsServer3D.body_set_space(rid,campus.get_world_3d().space)
	var m=campus.motion
	for key in p.ids:
		m.groups[key]=n.meta.moving[key]
		m.build(key,m.groups[key],m.modified.get(key))
	js.detail(p.loaded.trim_prefix("res://"))
	p.root.visible=true
	p.stage=3
	p.erase("next")
	active[p.path]=p

func _release(p:Dictionary,evict:=true)->void:
	var m=campus.motion
	for key in p.ids:
		if m.moving.has(key) or m.grip==key or m.following==key:return
	for key in p.ids:
		var g:Dictionary=m.groups[key]
		var cell:=Vector2i(floori(g.center.x/6.),floori(g.center.z/6.))
		m.nearby[cell].erase(key)
		if m.nearby[cell].is_empty():m.nearby.erase(cell)
		for part in g.parts:
			if part.body.is_valid():
				m.bodies.erase(part.body)
				PhysicsServer3D.free_rid(part.body)
			campus.seats.pans.erase(part.name)
		m.groups.erase(key)
	for label in p.labels:campus.handles.erase(label)
	for source in p.sources:
		var table:Dictionary=campus.seats.colliders
		if table.has(source):
			table[source]=table[source].filter(func(entry):return not entry[0] in p.bodies.values())
			if table[source].is_empty():table.erase(source)
	for rid in p.bodies.values():
		campus.shapes_per_body.erase(rid)
		PhysicsServer3D.free_rid(rid)
	js.unref(p.loaded.trim_prefix("res://"))
	p.root.visible=false
	p.root.queue_free()
	used-=p.cost
	p.loaded=""
	p.stage=0
	active.erase(p.path)
	for field in ["instances","root","ids","bodies","sources","labels"]:p.erase(field)
	if evict:evicted+=1

func _exit_tree()->void:
	for p in active.values():
		for rid in p.bodies.values():PhysicsServer3D.free_rid(rid)
	for p in pending.values():js.drop(p.target.trim_prefix("res://"))
	super._exit_tree()
