extends SceneTree
## Reproducible per-recipe GPU swatches and exact material-ID calibration. The cards
## are diagnostics, never loaded by gameplay and never counted as campus evidence.
## Run with Vulkan at 1280x800 and no viewport post AA.
const Atmosphere=preload("res://scripts/rendering/atmosphere.gd")
const OUTPUT:="res://reports/material_swatches/"
const NX:=16
const NY:=10
const N:=NX*NY
var config:Dictionary=Atmosphere.defaults()
var a=Atmosphere.new()
var cards:Array[MeshInstance3D]=[]
var board:Node3D
func get_value(key:String):return config.get(key)
func set_value(key:String,value):config[key]=value
func _init():
	render_cards.call_deferred()

func card()->ArrayMesh:
	var v=PackedVector3Array()
	var n=PackedVector3Array()
	var ts=PackedFloat32Array()
	var uv=PackedVector2Array()
	var uv2=PackedVector2Array()
	var tris=PackedInt32Array()
	var intervals=[-1.,-.985,-.942,-.852,-.60,0.,.60,.852,.942,.985,1.]
	var size=intervals.size()
	for back in [false,true]:
		var sign_z=-1. if back else 1.
		for j in size:
			var y:float=intervals[j]
			for i in size:
				var x:float=intervals[i]
				var h:float=.074-.031*(pow(absf(x),21.)+pow(absf(y),21.))
				v.append(Vector3(x*.473,y*.473,h*sign_z))
				var sx:float=1.376*pow(x,20.)*signf(x)
				var sy:float=1.376*pow(y,20.)*signf(y)
				n.append(Vector3(sx,sy,sign_z).normalized())
				var t:=Vector3(1.,0.,-sx*sign_z).normalized()
				ts.append_array(PackedFloat32Array([t.x,t.y,t.z,sign_z]))
				uv.append(Vector2((1.+x)/2.,(1.-y)/2.))
				uv2.append(Vector2((1.+x)/2.,(1.+y)/2.))
				var at=v.size()-1
				if j>0 and i>0:
					var a0=at-size-1
					var a1=at-size
					var a2=at-1
					tris.append_array(PackedInt32Array([a0,a1,a2,a2,a1,at] if back else [a0,a2,a1,a2,at,a1]))
	var arrays=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=v
	arrays[Mesh.ARRAY_NORMAL]=n
	arrays[Mesh.ARRAY_TANGENT]=ts
	arrays[Mesh.ARRAY_TEX_UV]=uv
	arrays[Mesh.ARRAY_TEX_UV2]=uv2
	arrays[Mesh.ARRAY_INDEX]=tris
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh

func setup_board():
	root.size=Vector2i(1280,800)
	root.msaa_3d=Viewport.MSAA_DISABLED
	root.use_taa=false
	root.screen_space_aa=Viewport.SCREEN_SPACE_AA_DISABLED
	root.scaling_3d_scale=1.
	config.shadows=false
	config.ssao=false
	config.ssil=false
	config.glow=false
	config.fog=false
	config.freeze_weather=true
	config.wind_speed=0.
	board=Node3D.new()
	root.add_child(board)
	board.add_child(a)
	a.setup(self)
	var eye:=Camera3D.new()
	eye.set_orthogonal(NY,.001,50.)
	eye.position=Vector3(0.,5.,22.)
	board.add_child(eye)
	eye.current=true
	var backing:=MeshInstance3D.new()
	var box:=QuadMesh.new()
	box.size=Vector2(NX,NY)
	var back:=ShaderMaterial.new()
	back.shader=Shader.new()
	back.shader.code="""shader_type spatial;
	render_mode unshaded, cull_disabled;
	void fragment(){
		float tick=mod(floor(UV.x*128.)+floor(UV.y*80.),2.);
		ALBEDO=mix(vec3(.024,.032,.042),vec3(.059,.076,.097),tick);
	}"""
	box.material=back
	backing.mesh=box
	backing.position=Vector3(0.,5.,-.38)
	board.add_child(backing)
	var mesh=card()
	for i in N:
		var one:=MeshInstance3D.new()
		one.mesh=mesh
		one.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		one.position=Vector3((i%NX)-.5*(NX-1),NY-.5-floori(i/float(NX)),0.)
		board.add_child(one)
		cards.append(one)

func capture()->Image:
	for j in 4:await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func render_cards():
	if not RenderingServer.get_rendering_device():
		push_error("A real Vulkan renderer is required")
		quit(1)
		return
	setup_board()
	for school in ["hanasakigawa","haneoka","tsukinomori"]:
		var folder=OUTPUT+school+"/"
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
		a.clear_campus()
		a.queue_campus(school)
		while a.campus_progress()<1.:await process_frame
		config.hour={"hanasakigawa":12.,"haneoka":9.6,"tsukinomori":9.58}[school]
		a.set_campus(school)
		var labels:Array=a.library.recipes.keys()
		labels.sort()
		var count:=0
		var index:={}
		for page in ceili(labels.size()/float(N)):
			for i in N:
				var ix=page*N+i
				cards[i].visible=ix<labels.size()
				cards[i].material_override=a.get_material(labels[ix]) if ix<labels.size() else null
			a.set_inspector(0)
			var beauty=await capture()
			var filename="sheet_%02d.png"%(page+1)
			if beauty.save_png(folder+filename)!=OK:
				push_error("Unable to write "+folder+filename)
				quit(2)
				return
			a.set_inspector(5)
			var ids=await capture()
			for i in N:
				var ix=page*N+i
				if ix>=labels.size():break
				var x=(i%NX)
				var y=floori(i/float(NX))
				var color:Color=ids.get_pixel(int((x+.5)*ids.get_width()/NX),int((y+.5)*ids.get_height()/NY))
				index[labels[ix]]={"tile":filename,"row":y+1,"column":x+1,"id_rgb8":[color.r8,color.g8,color.b8]}
				count+=1
		var out:=FileAccess.open(folder+"index.json",FileAccess.WRITE)
		out.store_string(JSON.stringify(index,"  "))
		out.close()
		print(school," ",count," cards ",a.stats().errors," errors")
	for one in cards:one.material_override=null
	a.clear_campus()
	quit()

