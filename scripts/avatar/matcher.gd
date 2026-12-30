extends RefCounted
## Rows contain four future samples, velocity, contacts, eight joints, root and rotations.
## The offline inverted index narrows the search. Every shortlisted row is scored in 69D.
const ROOT := "res://assets/motion/"
const ROW := 160
const VECTORS := 23
const HORIZONS := [.2,.4,.6,1.]
var catalog:Dictionary
var rows:PackedFloat32Array
var scale:PackedFloat32Array
var centers:PackedVector3Array
var vectors:PackedVector3Array
var clusters:Array[PackedInt32Array]=[]
var query:PackedFloat32Array
var normalized:PackedVector3Array
var predicted:PackedVector3Array
var matched:PackedVector3Array
var candidates:PackedInt32Array
var costs:PackedFloat32Array
var frame:=-1
var phase:=0.
var elapsed:=0.
var switches:=0
var serial:=0
var last_us:=0
var tested:=0
var cost:=0.
var cadence:=1.
var stride:=1.
var clip:Dictionary
var root_delta:=Vector3.ZERO
var nominal:=1.
var cfg:Dictionary
var selected_time:=0.
var yaw_step:=0.

func open(settings:Dictionary)->bool:
	cfg=settings
	if not FileAccess.file_exists(ROOT+"catalog.json"):return false
	catalog=JSON.parse_string(FileAccess.get_file_as_string(ROOT+"catalog.json"))
	rows=FileAccess.get_file_as_bytes(ROOT+"db.mm").to_float32_array()
	if rows.size()!=int(catalog.frames)*ROW or catalog.stride!=ROW:return false
	var f:=FileAccess.open(ROOT+"search.mm",FileAccess.READ)
	if not f:return false
	var n:=f.get_32()
	if f.get_32()!=catalog.frames or n>512:return false
	scale=f.get_buffer(69*4).to_float32_array()
	centers=f.get_buffer(69*4*n).to_vector3_array()
	for k in n:
		var count:=f.get_32()
		clusters.append(f.get_buffer(count*4).to_int32_array())
	# The pre-scaled rows trade 6.1 MiB for avoiding 69 scalar multiplies per candidate.
	vectors=f.get_buffer(69*4*catalog.frames).to_vector3_array()
	if vectors.size()!=VECTORS*int(catalog.frames):return false
	query.resize(69)
	predicted.resize(4)
	matched.resize(4)
	return f.get_position()==f.get_length() and n>0

func reset()->void:
	elapsed=0.
	frame=-1
	phase=0.
	selected_time=0.
	cadence=1.
	stride=1.
	clip={}
	candidates.clear()
	costs.clear()
	cost=0.
	tested=0
	last_us=0
	matched.fill(Vector3.ZERO)
	predicted.fill(Vector3.ZERO)

func quat(index:int,offset:=0)->Quaternion:
	var b:=(frame+offset)*ROW+72+index*4
	return Quaternion(rows[b],rows[b+1],rows[b+2],rows[b+3]).normalized()

func sample(index:int)->Quaternion:
	var q:=quat(index)
	return q.slerp(quat(index,1),phase) if rows[frame*ROW+158]>0. else q

func value(index:int)->float:
	var b:=frame*ROW
	return lerpf(rows[b+index],rows[b+ROW+index],phase) if rows[b+158]>0. else rows[b+index]

func _predict(vel:Vector3,wish:Vector3,turn:float,leg:float)->void:
	var goal:=wish/maxf(leg,.65)
	var speed:=goal.length()
	# The capture floor was short. Preserve walk/run classification at game speeds,
	# then realize the excess distance with playback rate and stride adaptation.
	var ratio:=minf(1.,lerpf(1.27,2.58,smoothstep(1.8,4.55,speed))/maxf(.01,speed))
	var now:=vel/maxf(.65,leg)*ratio
	goal*=ratio
	for k in 4:
		var t:float=HORIZONS[k]
		var yaw:=clampf(turn,-4.8*t,4.8*t)
		var tau:=.105 if speed<.05 else .16
		var offset:=goal*t+(now-goal)*(tau*(1.-exp(-t/tau)))
		predicted[k]=offset*leg/ratio
		query[k*4]=offset.x
		query[k*4+1]=offset.z
		query[k*4+2]=-sin(yaw)
		query[k*4+3]=-cos(yaw)
	query[16]=lerpf(now.x,goal.x,.38)
	query[17]=lerpf(now.z,goal.z,.38)
	query[18]=clampf(turn*2.5,-3.,3.)

func _find(measured:PackedFloat32Array,locked:Array)->int:
	var start:=Time.get_ticks_usec()
	for j in 2:query[19+j]=1. if locked[j] else 0.
	for j in 48:
		var measured_value:=measured[j]
		query[21+j]=lerpf(value(21+j),measured_value,.36 if j%6<3 else .20) if frame>=0 else measured_value
	var weighted:=query.duplicate()
	for i in 69:weighted[i]*=scale[i]
	normalized=weighted.to_byte_array().to_vector3_array()
	var tw:float=cfg.mm_path
	var pw:float=cfg.mm_pose
	var fw:float=cfg.mm_feet
	var shortlist:PackedInt32Array=[]
	var ranks:PackedFloat32Array=[]
	var probes:=16
	var minimum:=6 if tw==pw and pw==fw else 12
	var triplets:=PackedFloat32Array()
	triplets.resize(VECTORS)
	for j in VECTORS:triplets[j]=tw if j<6 else (fw if j==6 else pw)
	for c in clusters.size():
		var total:=0.
		var b:=c*VECTORS
		for j in VECTORS:
			total+=centers[b+j].distance_squared_to(normalized[j])*triplets[j]
		# Vector 6 packs yaw rate followed by the two foot contact flags.
		var yaw_error:=centers[b+6].x-normalized[6].x
		total+=yaw_error*yaw_error*(tw-fw)
		if ranks.size()<probes or total<ranks[-1]:
			var at:=ranks.bsearch(total)
			ranks.insert(at,total)
			shortlist.insert(at,c)
			if ranks.size()>probes:
				ranks.resize(probes)
				shortlist.resize(probes)
	var pool:=PackedInt32Array()
	if frame>=0 and rows[frame*ROW+158]>=2:pool.append(frame)
	for rank in shortlist.size():
		pool.append_array(clusters[shortlist[rank]])
		if rank+1>=minimum and pool.size()>=610:break
	costs.clear()
	candidates.clear()
	tested=pool.size()
	var seen:=false
	for id in pool:
		var b:=id*ROW
		var same:=id==frame
		if same:
			if seen:continue
			seen=true
		if not same and frame>=0 and abs(id-frame)<9 and rows[b+156]==rows[frame*ROW+156]:continue
		var score:=0. if same else .28
		# Lower bounds allow skipping the high-dimensional pose tail.
		var cutoff:=costs[-1] if costs.size()>=4 else INF
		var v:=id*VECTORS
		var foot:=vectors[v+6]-normalized[6]
		score+=tw*foot.x*foot.x+fw*(foot.y*foot.y+foot.z*foot.z)
		score+=tw*(vectors[v+5].distance_squared_to(normalized[5])+
			vectors[v+4].distance_squared_to(normalized[4])+
			vectors[v+1].distance_squared_to(normalized[1]))
		if score>cutoff and not same:continue
		score+=tw*(vectors[v+0].distance_squared_to(normalized[0])+
			vectors[v+2].distance_squared_to(normalized[2])+
			vectors[v+3].distance_squared_to(normalized[3]))
		if score>cutoff and not same:continue
		score+=pw*(vectors[v+13].distance_squared_to(normalized[13])+
			vectors[v+14].distance_squared_to(normalized[14])+
			vectors[v+15].distance_squared_to(normalized[15])+
			vectors[v+16].distance_squared_to(normalized[16]))
		if score>cutoff and not same:continue
		score+=pw*(vectors[v+7].distance_squared_to(normalized[7])+
			vectors[v+8].distance_squared_to(normalized[8])+
			vectors[v+9].distance_squared_to(normalized[9])+
			vectors[v+10].distance_squared_to(normalized[10])+
			vectors[v+11].distance_squared_to(normalized[11])+
			vectors[v+12].distance_squared_to(normalized[12])+
			vectors[v+17].distance_squared_to(normalized[17])+
			vectors[v+18].distance_squared_to(normalized[18])+
			vectors[v+19].distance_squared_to(normalized[19])+
			vectors[v+20].distance_squared_to(normalized[20])+
			vectors[v+21].distance_squared_to(normalized[21])+
			vectors[v+22].distance_squared_to(normalized[22]))
		if same:score*=.71
		elif rows[b+158]<11.:score+=.45
		if score>=cutoff:continue
		var pos:=costs.bsearch(score)
		costs.insert(pos,score)
		candidates.insert(pos,id)
		if costs.size()>4:
			costs.resize(4)
			candidates.resize(4)
	serial+=1
	last_us=Time.get_ticks_usec()-start
	if candidates.is_empty():return frame
	cost=costs[0]
	return candidates[0]

var query_interval:=.133

func tick(dt:float,vel:Vector3,wish:Vector3,turn:float,leg:float,pose:PackedFloat32Array,locked:Array)->bool:
	elapsed+=dt
	selected_time+=dt
	var speed:=vel.length()
	_predict(vel,wish,turn,leg)
	root_delta=Vector3.ZERO
	yaw_step=0.
	if frame>=0:
		var b:=frame*ROW
		var advance:=dt*30.*cadence
		if rows[b+158]>0.:
			var displacement:=Vector3(rows[b+ROW+69]-rows[b+69],0.,rows[b+ROW+70]-rows[b+70])
			root_delta=displacement.rotated(Vector3.UP,-rows[b+71])*advance*leg
			yaw_step=angle_difference(rows[b+71],rows[b+ROW+71])*advance
		phase+=advance
		var steps:=mini(floori(phase),int(rows[b+158]))
		phase=clampf(phase-steps,0.,.9999)
		frame+=steps
	var changed:=false
	var end:=frame>=0 and rows[frame*ROW+158]<2.
	if frame<0 or end or elapsed>=(.083 if absf(turn)>.55 else query_interval):
		elapsed=0.
		var next:=_find(pose,locked)
		if next!=frame:
			changed=true
			frame=next
			phase=0.
			selected_time=0.
			switches+=1
			clip=catalog.clips[int(rows[frame*ROW+156])]
		if frame>=0:
			# Sliding within one take, including continuation queries.
			var first:=frame-mini(7,int(rows[frame*ROW+157]))
			var last:=frame+mini(9,int(rows[frame*ROW+158]))
			nominal=0.
			for j in range(first,last+1):
				var offset:=j*ROW
				nominal+=Vector2(rows[offset+16],rows[offset+17]).length()
			nominal/=last-first+1
	if frame<0:return false
	var ratio:=speed/maxf(.48,nominal*leg)
	cadence=lerpf(cadence,clampf(pow(ratio,.62),.68,1.51),1.-exp(-12.*dt))
	var factor:=clampf(ratio/cadence,.68,1.36)
	stride=lerpf(stride,lerpf(1.,factor,cfg.mm_stride),1.-exp(-14.*dt))
	for k in 4:matched[k]=Vector3(value(k*4),0.,value(k*4+1))*leg*stride
	return changed
