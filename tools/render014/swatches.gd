extends SceneTree
## Diagnostic boxes only. Keep their test lighting separate from the campus captures.
## Compare the finish controls on the same geometry, lights and camera in Forward+.
const P=preload("res://scripts/rendering/paint_library.gd")
const OUTPUT="res://reports/render014/swatches/"
var p=P.new()
func _initialize():
	_vulkan.call_deferred()

func _vulkan():
	if not RenderingServer.get_rendering_device():
		push_error("GPU required")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	root.size=Vector2i(960,540)
	root.msaa_3d=Viewport.MSAA_2X
	root.use_taa=false
	var eye=Camera3D.new()
	var env=Environment.new()
	env.background_mode=Environment.BG_SKY
	env.sky=Sky.new()
	env.sky.sky_material=ProceduralSkyMaterial.new()
	env.ambient_light_source=Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy=.42
	env.tonemap_mode=Environment.TONE_MAPPER_ACES
	env.tonemap_exposure=.76
	eye.environment=env
	root.add_child(eye)
	eye.position=Vector3(0.,1.,3.)
	eye.look_at(Vector3.ZERO)
	eye.fov=50.
	var sun=DirectionalLight3D.new()
	root.add_child(sun)
	sun.light_energy=1.6
	sun.rotation_degrees=Vector3(-53,43,0)
	sun.shadow_enabled=true
	var cards=[]
	for y in 3:
		for x in 5:
			var b=MeshInstance3D.new()
			b.mesh=_card()
			b.position=Vector3((x-2)*.88,(1-y)*.86,0.)
			root.add_child(b)
			cards.append(b)
	var floor_=MeshInstance3D.new()
	floor_.mesh=PlaneMesh.new()
	floor_.mesh.size=Vector2(12.,12.)
	floor_.position.y=-1.31
	root.add_child(floor_)
	var backing=MeshInstance3D.new()
	backing.mesh=QuadMesh.new()
	backing.mesh.size=Vector2(6.,4.)
	backing.position=Vector3(0.,0.,-.64)
	root.add_child(backing)
	var roof:=Image.create(4,4,false,Image.FORMAT_RF)
	roof.fill(Color(-3.,0.,0.,1.))
	RenderingServer.global_shader_parameter_set("bw_roof",Vector4(-8.,-8.,16.,16.))
	RenderingServer.global_shader_parameter_set("bw_wind",Vector4(0.,0.,5.94,0.))
	var schools={
		"hanasakigawa":["Maple","Cedar","Alum","Hall / Satin steel","Hall / Waxed maple","Asphalt","Marble","Glass","Hall / Frosted lite","Leaf","Concrete","Lawn","PoolWater","__palette__","Hall / Brushed aluminium"],
		"haneoka":["Oak","SchoolDesk","Steel","Asphalt","Lino","Wall","GymFloor","SkyGlass","Glass","Leaf","Paver","Stair","IndoorWater","__palette__","Alum"],
		"tsukinomori":["Checker","SchoolDesk","Brass","SakuraFrame","Limestone","Paver","Bell","IceGlass","PanelGlass","Leaf:#163e39","Concrete","MainBrick","PoolWater","__palette__","INTNickel"],
	}
	for school in schools:
		p.set_campus(school,ImageTexture.create_from_image(roof))
		cards[13].mesh=_card(int(p.recipes["Steel"]["slot"]))
		for i in cards.size():
			var attrs:={"framed_pane":1.,"outer_pane":1.,"HNK_FacadeExposure":1.,"HNK_OuterNormal":[0.,-1.,0.]}
			cards[i].material_override=p.get_material(schools[school][i],attrs if i==7 or i==8 else {})
		backing.material_override=p.get_material("Brick")
		floor_.material_override=p.get_material("Parquet")
		print(school, p.stats())
		for mode in [0,1,2,3]:
			var finish=[Vector4(0.,0.,0.,1.),Vector4.ONE,Vector4.ONE,Vector4(1.,1.,0.,1.)][mode]
			RenderingServer.global_shader_parameter_set("bw_finish",finish)
			RenderingServer.global_shader_parameter_set("bw_storm",Vector4(0.,0.,1. if mode>=2 else 0.,0.))
			RenderingServer.global_shader_parameter_set("bw_conditions",Vector4(1.,.92,.8,1.) if mode>=2 else Vector4(0.,0.,0.,1.))
			for k in 8:await RenderingServer.frame_post_draw
			var img=root.get_texture().get_image()
			if img.save_png(ProjectSettings.globalize_path(OUTPUT+school+str(mode)+".png"))!=OK:
				quit(2)
				return
		p.clear_campus()
	var index:=FileAccess.open(OUTPUT+"labels.json",FileAccess.WRITE)
	index.store_string(JSON.stringify(schools,"  "))
	index.close()
	quit()

func _card(slot:=-1) -> ArrayMesh:
	var cube=BoxMesh.new()
	cube.size=Vector3(.87,.85,.012)
	var faces:=cube.get_mesh_arrays()
	var uv2:=PackedVector2Array()
	for v in faces[Mesh.ARRAY_VERTEX]:
		uv2.append(Vector2((v.x/.87)+.5,(v.y/.85)+.5) if slot<0 else Vector2(slot,0.))
	faces[Mesh.ARRAY_TEX_UV2]=uv2
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,faces)
	return mesh
