extends RefCounted
## The precomputed clear air contains no solar disc. Rotation, clouds, ground,
## twilight, city light and moon phase are evaluated in the active sky material.
const ANGLES:=[-8.,-4.,0.,4.,9.,20.,42.,76.]

static func install(material:ShaderMaterial) -> void:
	var bytes:=FileAccess.get_file_as_bytes("res://assets/airlight.bw")
	var stride:=256*96*8
	if bytes.size()!=ANGLES.size()*stride:
		push_error("Invalid airlight atlas")
		return
	var layers:Array[Image]=[]
	for i in ANGLES.size():
		layers.append(Image.create_from_data(256,96,false,Image.FORMAT_RGBAH,bytes.slice(i*stride,(i+1)*stride)))
	var volume:=ImageTexture3D.new()
	if volume.create(Image.FORMAT_RGBAH,256,96,layers.size(),false,layers)!=OK:push_error("HDRI volume")
	material.set_shader_parameter("airlight",volume)

static func slice(altitude:float) -> float:
	for i in range(1,ANGLES.size()):
		if altitude<ANGLES[i]:
			return (float(i)-.5+smoothstep(ANGLES[i-1],ANGLES[i],altitude))/ANGLES.size()
	return 1.-.5/ANGLES.size()

static func display_lut() -> Texture3D:
	# A restrained display-referred grade. Retain warm plaster, cool
	# shadow chroma and a neutral paper white. Godot indexes R across each row.
	const N:=32
	var layers:Array[Image]=[]
	for b in N:
		var img:=Image.create(N,N,false,Image.FORMAT_RGBAH)
		for g in N:
			for r in N:
				var v:=Vector3(r,g,b)/(N-1.)
				var y:=v.dot(Vector3(.2126,.7152,.0722))
				var w:=4.*y*(1.-y)
				var tint:=Vector3(.0,.003,.014).lerp(Vector3(.023,.009,-.009),smoothstep(.20,.85,y))
				var rgb:=v+(v-Vector3.ONE*y)*(.029*w)+w*(tint+Vector3.ONE*(y-.48)*.028)
				img.set_pixel(r,g,Color(rgb.x,rgb.y,rgb.z).clamp())
		layers.append(img)
	var lut:=ImageTexture3D.new()
	if lut.create(Image.FORMAT_RGBAH,N,N,N,false,layers)!=OK:push_error("Display LUT")
	return lut
