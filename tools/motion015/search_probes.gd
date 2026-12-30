extends SceneTree
# Synthetic motion queries with the unmodified game matcher and baked index.
# No render or character simulation here. The Python verifier exhaustively
# scores the same vectors and compares ANN candidate order with the full set.
func _initialize()->void:
	var mm=load("res://matcher.gd").new()
	var options={"mm_path":1.,"mm_pose":1.,"mm_feet":1.,"mm_stride":1.}
	if not mm.open(options):
		quit(2)
		return
	var rng:=RandomNumberGenerator.new()
	rng.seed=1571515
	var all:=[]
	for i in 480:
		var clip:Dictionary=mm.catalog.clips[rng.randi_range(0,mm.catalog.clips.size()-1)]
		var id:=int(clip.start)+rng.randi_range(0,int(clip.count)-11)
		var mode:=i%6
		if mode==1:id=int(clip.start)+int(clip.count)-rng.randi_range(1,2)
		mm.frame=-1 if mode==0 else id
		mm.phase=rng.randf()
		var row:=id*160
		var current:=Vector3(mm.rows[row+16],0,mm.rows[row+17])
		var turn:=0.
		var target:=Vector3.FORWARD*1.8
		if mode==2:
			turn=rng.randf_range(-1.75,1.75)
			target=target.rotated(Vector3.UP,turn)
		elif mode==3:
			turn=rng.randf_range(-3.14159,3.14159)
			target=(Vector3.FORWARD*4.8).rotated(Vector3.UP,turn)
		elif mode==4:
			target=Vector3.ZERO
		elif mode==5:
			target=[Vector3.LEFT,Vector3.RIGHT,Vector3.BACK][rng.randi_range(0,2)]*1.8
		elif mode==0:
			current=Vector3.ZERO
		var leg:=rng.randf_range(.83,1.16)
		var measured:PackedFloat32Array=mm.rows.slice(row+21,row+69)
		for j in 48:measured[j]+=rng.randfn(0.,.025 if j%6<3 else .135)
		var feet:=[mm.rows[row+19]>.5,mm.rows[row+20]>.5]
		var sets:=[[1.,1.,1.],[1.,1.,1.],[1.,1.,1.],[1.,1.,1.],[3.3,.4,.5],[.4,2.,3.2]]
		var weights:Array=sets[int(i/6)%sets.size()]
		options.mm_path=weights[0]
		options.mm_pose=weights[1]
		options.mm_feet=weights[2]
		mm._predict(current,target,turn,leg)
		var choice:int=mm._find(measured,feet)
		all.append({"mode":mode,"query":Array(mm.query),"frame":mm.frame,"weights":weights,
			"choice":choice,"cost":mm.cost,"ids":Array(mm.candidates),"costs":Array(mm.costs),
			"us":mm.last_us,"tested":mm.tested})
	FileAccess.open("res://queries.json",FileAccess.WRITE).store_string(JSON.stringify(all,"",false,true))
	quit()
