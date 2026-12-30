extends Node
## Only range-limited decorations without interactive handles live here.
## Geometry, physics and picking for doors, lifts, walls and floors always stay resident.
const PlatformIO=preload("res://scripts/core/platform_io.gd")
const Web=preload("res://scripts/core/web_asset_manager.gd")
var web:=OS.has_feature("web")
var mobile:=RenderingServer.get_current_rendering_method()=="mobile"
var memory_low:=false
const Geo=preload("geometry.gd")
const Bank=preload("mesh_bank.gd")
const BUDGET_US:=1350
const SOFT_BYTES:=420*1048576
var campus:Node3D
var pages:Array
var pending:Dictionary={}
var active:Dictionary={}
var building:Array=[]
var wanted:Array=[]
var seat_lock:=Vector3.INF
var pressure:=false
var used:=0
var misses:=0
var evicted:=0
var failures:=0
var last_cost:=0
var _last:=Vector3.INF
var _timer:=0.
var _elapsed:=0.
var _scale:=1.
var _destination:=Vector3.INF
var _ticket:=0

# Keep the current camera loaded until the new location has its nearby pages.
func reserve(point:Vector3)->bool:
	if not point.is_finite():return false
	_ticket+=1
	var ticket:=_ticket
	_destination=point
	_timer=0.
	var start:=Time.get_ticks_msec()
	while true:
		var ready:=true
		for p in pages:
			if p.stage!=3 and p.center.distance_to(point)<=_range(p)+2.:
				ready=false
				break
		if ready or Time.get_ticks_msec()-start>(30000 if web else 2000):
			_destination=Vector3.INF
			_timer=0.
			return ready
		await get_tree().process_frame
		if ticket!=_ticket:return false
	return false

func _range(p:Dictionary)->float:
	if web:return minf(campus._last_distance,17. if Web.host().small else 26.)+p.radius
	return minf(campus._last_distance,p.limit*_scale)+p.radius+3.

func setup(owner_node:Node3D,list:Array)->void:
	campus=owner_node
	pages=list
	process_mode=Node.PROCESS_MODE_ALWAYS
	set_process(false)
	for p in pages:
		p.center=Geo.v(p.center)
		p.touch=0
		p.refs=0
		p.stage=0

func refresh()->void:
	_scale=clampf(.5+.5*campus._last_lod,.55,2.5)
	for p in active.values():
		for pair in p.instances:campus.set_range(pair,pair[3])
	_timer=0.

func prime(at:Vector3)->void:
	_last=at
	_plan(at,Vector3.ZERO,Vector3.FORWARD,true)
	if web:wanted=wanted.filter(func(p):return p.center.distance_to(at)<=p.radius+2.)
	while not wanted.is_empty() or not pending.is_empty() or not building.is_empty():
		_run(4700)
		await get_tree().process_frame

func _process(dt:float)->void:
	var cam:=get_viewport().get_camera_3d()
	if not cam or not campus.visible:return
	var at:=cam.global_position
	_timer-=dt
	_elapsed+=dt
	if _timer<=0. or at.distance_squared_to(_last)>25.:
		var velocity:=(at-_last)/maxf(_elapsed,.001)
		if at.distance_squared_to(_last)>625.:velocity=Vector3.ZERO
		_last=at
		_timer=.085
		_elapsed=0.
		_plan(at,velocity,-cam.global_basis.z,false)
	_run((680 if memory_low else 980) if mobile else BUDGET_US)

func _plan(at:Vector3,velocity:Vector3,forward:Vector3,initial:bool)->void:
	var t:=Time.get_ticks_msec()
	var gpu:=Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)
	pressure=memory_low or used>(168*1048576 if mobile else SOFT_BYTES) or gpu>(1536. if mobile else 4096.)*1048576. or OS.get_static_memory_usage()>(1024 if mobile else 2048)*1048576
	var reach:=clampf(velocity.length()*.4,0.,28.)
	var lead:=velocity.limit_length(72.)*.35
	var pad:=5. if web else (8. if initial or pressure else 14.)
	var oldest:Dictionary={}
	wanted.clear()
	for p in pages:
		var offset:Vector3=p.center-at
		var limit:=_range(p)
		var gap:=offset.length()-limit
		var future:float=(offset-lead).length()-limit
		# Separate camera and predicted-route references. Neither may be evicted.
		p.refs=int(gap<=pad+reach)+int(future<=pad+reach)
		var reserved:bool=_destination.is_finite() and p.center.distance_to(_destination)<=limit+2.
		if reserved or (seat_lock.is_finite() and p.center.distance_to(seat_lock)<=limit+2.):p.refs+=1
		p.gap=gap
		if p.refs>0:
			p.touch=t
			if p.stage==0 and t>=p.get("retry",0):
				p.score=-1000. if reserved else minf(gap,future)-forward.dot(offset.normalized())*3.
				if gap<0. and not initial:misses+=1
				wanted.append(p)
		elif p.stage==3 and gap>pad+6. and t-p.touch>(700 if pressure else 5500):
			if oldest.is_empty() or oldest.touch>p.touch:oldest=p
	wanted.sort_custom(func(a,b):return a.score<b.score)
	if not oldest.is_empty():
		active.erase(oldest.path)
		oldest.root.visible=false
		oldest.root.queue_free()
		oldest.erase("root")
		oldest.erase("instances")
		oldest.stage=0
		used-=int(oldest.bytes)
		evicted+=1

func _failed(p:Dictionary)->void:
	p.stage=0
	p.retry=Time.get_ticks_msec()+5000
	failures+=1
	push_warning("Detail page unavailable: "+p.path)

func _run(budget:int)->void:
	var start:=Time.get_ticks_usec()
	for path in pending.keys():
		if web:
			var token:=str(path).trim_prefix("res://")
			var state:=int(Web.host().status(token))
			if pending[path].refs==0 or state<0:
				Web.host().drop(token)
				var cancelled:Dictionary=pending[path]
				pending.erase(path)
				cancelled.stage=0
				if state<0:_failed(cancelled)
				continue
			if state==0:continue
			if Time.get_ticks_usec()-start>=budget:break
		if PlatformIO.threaded() and ResourceLoader.load_threaded_get_status(path)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:continue
		var bank:=ResourceLoader.load_threaded_get(path) if PlatformIO.threaded() else PlatformIO.bank(path)
		if web:Web.host().drop(str(path).trim_prefix("res://"))
		var p:Dictionary=pending[path]
		pending.erase(path)
		if not bank is Bank:
			_failed(p)
			continue
		p.stage=2
		p.bank=bank
		p.instances=[]
		p.root=Node3D.new()
		p.root.visible=false
		add_child(p.root)
		active[path]=p
		building.append(p)
		used+=int(p.bytes)
	while pending.size()+building.size()<(3 if web else (1 if memory_low or not PlatformIO.threaded() else (3 if mobile else 5))) and not wanted.is_empty():
		var p:Dictionary=wanted.pop_front()
		if p.stage!=0 or pending.has(p.path) or active.has(p.path):continue
		if PlatformIO.threaded() and ResourceLoader.load_threaded_request(p.path,"",false,ResourceLoader.CACHE_MODE_IGNORE)!=OK:
			_failed(p)
			continue
		p.stage=1
		if web:Web.host().request(str(p.path).trim_prefix("res://"),p.score)
		pending[p.path]=p
	while not building.is_empty() and Time.get_ticks_usec()-start<budget:
		var p:Dictionary=building.front()
		var row:Array=p.rows[p.instances.size()]
		var g:Array=row[1]
		var m:ArrayMesh=p.bank.meshes[int(g[0])]
		# An ArrayMesh duplicate can force a synchronous GPU readback. A single
		# instance can bind a different light circuit without copying its geometry.
		var overrides:=[]
		for s in g[1].size():
			var mat:Material=campus.all_materials[int(g[1][s])]
			var bound:=m.surface_get_material(s)
			if bound==null:m.surface_set_material(s,mat)
			elif bound!=mat:overrides.append(s)
		if not overrides.is_empty() and g[4].size()>1:
			# Compatibility path for older manifests. The current baker pins these.
			m=m.duplicate(false)
			for s in overrides:m.surface_set_material(s,campus.all_materials[int(g[1][s])])
			overrides.clear()
		var pair:Array=campus.make_draw(int(row[0]),g,m,p.root)
		for s in overrides:
			pair[0].set_surface_override_material(s,campus.all_materials[int(g[1][s])])
		campus.set_range(pair,int(g[2]))
		p.instances.append(pair)
		if p.instances.size()==p.rows.size():
			if web:Web.host().detail(str(p.path).trim_prefix("res://"))
			p.root.visible=true
			p.stage=3
			p.erase("bank")
			building.pop_front()
	last_cost=Time.get_ticks_usec()-start

func _exit_tree()->void:
	_ticket+=1
	if PlatformIO.threaded():
		for path in pending:ResourceLoader.load_threaded_get(path)
	pending.clear()
	active.clear()
	building.clear()
	wanted.clear()
