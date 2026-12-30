extends RefCounted
## Per-school triangle grid for the finish over the physical support.
var campus:Node3D
var trees:PackedVector3Array
var doors:Dictionary
var grid:Dictionary={}
var roof:Image
var rect:Array
var source:=""

func setup(c:Node3D):
	campus=c
	var file=FileAccess.open_compressed("res://assets/audio/"+c.school+".bw",FileAccess.READ,FileAccess.COMPRESSION_ZSTD)
	var data=file.get_var()
	trees=data[1]
	doors=data[2]
	rect=c.data.roof.rect
	roof=c.get_meta("audio_roof",null) if c.has_meta("audio_roof") else null
	for mat in data[0]:
		var tris:PackedVector3Array=data[0][mat]
		for i in range(0,tris.size(),3):
			var a=tris[i]
			var b=tris[i+1]
			var d=tris[i+2]
			var low=a.min(b).min(d)/4.
			var high=a.max(b).max(d)/4.
			var face=[a,b,d,mat]
			for x in range(floori(low.x),floori(high.x)+1):
				for z in range(floori(low.z),floori(high.z)+1):
					var cell=Vector2i(x,z)
					if not grid.has(cell):grid[cell]=[]
					grid[cell].append(face)

func exposed(p:Vector3)->bool:
	if not roof:return true
	var u=floori((p.x-rect[0])/rect[2]*roof.get_width())
	var v=floori((p.z-rect[1])/rect[3]*roof.get_height())
	return u>=0 and v>=0 and u<roof.get_width() and v<roof.get_height() and p.y+.09>=roof.get_pixel(u,v).r

func finish(p:Vector3,box:Array)->String:
	var best:=-.105
	var found:=""
	var top=p+Vector3.UP*.078
	for f in grid.get(Vector2i(floori(p.x/4.),floori(p.z/4.)),[]):
		if absf(f[0].y-p.y)>.25 and absf(f[1].y-p.y)>.25 and absf(f[2].y-p.y)>.25:continue
		var hit=Geometry3D.ray_intersects_triangle(top,Vector3.DOWN,f[0],f[1],f[2])
		if hit!=null and hit.y-p.y>best:
			best=hit.y-p.y
			found=f[3]
	source=str(box[5]) if box.size()>5 else ""
	if not found.is_empty():return found
	var tag=source.to_lower()
	if "street" in tag or "asphalt" in tag:return "asphalt"
	if "walk" in tag or "paver" in tag:return "stone"
	if "deck" in tag or "oak" in tag:return "wood"
	if "field" in tag or "lawn" in tag:return "grass"
	if "soil" in tag or "sand" in tag:return "soil"
	if "gravel" in tag:return "gravel"
	if "metal" in tag:return "metal"
	return "concrete"

# Same world-space patch function as climate.gdshaderinc / roof.gdshaderinc.
func _hash(p:Vector2)->float:
	var q=(Vector3(p.x,p.y,p.x)*Vector3(.1031,.103,.0973)).posmod(1.)
	q+=Vector3.ONE*q.dot(Vector3(q.y,q.z,q.x)+Vector3.ONE*33.33)
	return fposmod((q.x+q.y)*q.z,1.)

func _noise(p:Vector2)->float:
	var i=p.floor()
	var t=p-i
	t=t*t*(Vector2.ONE*3.-2.*t)
	return lerpf(lerpf(_hash(i),_hash(i+Vector2.RIGHT),t.x),lerpf(_hash(i+Vector2.DOWN),_hash(i+Vector2.ONE),t.x),t.y)

func water(pos:Vector3,climate:Dictionary)->String:
	if climate.wetness<.16 or not exposed(pos):return ""
	var uv=Vector2(pos.x,pos.z)
	var patch=.64*_noise(uv*.87)+.36*_noise(uv*3.03)
	var depth:float=climate.puddles
	return "puddle" if depth*climate.wetness*smoothstep(.78-.58*depth,.96-.56*depth,patch)>.22 else "wet"
