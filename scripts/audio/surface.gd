extends RefCounted
## Per-school triangle grid for the finish over the physical support.
var campus:Node3D
var trees:PackedVector3Array
var doors:Dictionary
var grid:Dictionary={}
var basin:Image
var manager
var roof:Image
var rect:Array
var source:=""

func setup(c:Node3D):
	campus=c
	basin=Image.create_from_data(1024,1024,false,Image.FORMAT_R8,FileAccess.get_file_as_bytes("res://assets/schools/"+c.school+"/basins.bw"))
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

# Matches the shader's projected sun samples and basin retention.
func water(pos:Vector3,climate:Dictionary,material:String="",up:float=1.)->String:
	if not exposed(pos) or manager==null:return ""
	var uv=Vector2(pos.x,pos.z)
	var grid=(uv-Vector2(rect[0],rect[1]))/Vector2(rect[2],rect[3])*1024.
	var patch:float=.64*manager.noise(uv*.87)+.36*manager.noise(uv*3.03)+basin.get_pixelv(Vector2i(grid)).r-.502
	var shade:float=manager.obscuration(pos)
	var light:Vector3=manager.light_direction
	for d in [1.5,3.,6.,12.]:
		if not exposed(pos+light*d/maxf(.01,Vector2(light.x,light.z).length())):shade=1.
	var film:=lerpf(climate.wetness,manager.shadow_film,shade)
	if film<.16:return ""
	var drain:float={"stone":.86,"grass":.08,"soil":.42,"gravel":.42}.get(material,1.)
	var depth:=lerpf(climate.puddles,manager.shadow_pool,shade)*drain*smoothstep(.958,.999,up)
	var pooled:=film*smoothstep(.12,.79,depth)*smoothstep(.89-.43*depth,.99-.43*depth,patch)
	return "puddle" if pooled>.22 else "wet"
