extends SceneTree
## Diagnostic scene using the original A207 floor, ceiling and fixtures.
## Rendered separately so that camera, lighting, and receiver can be isolated.
const G=preload("res://scripts/world/geometry.gd")
const Library=preload("res://scripts/rendering/paint_library.gd")
const LampPool=preload("res://scripts/rendering/lamp_bank.gd")
const OUTPUT="res://reports/render014/swatches/"
func _initialize():
	_shoot.call_deferred()

func _shoot():
	if not RenderingServer.get_rendering_device():
		push_error("GPU required")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var world=Node3D.new()
	root.add_child(world)
	root.size=Vector2i(800,450)
	root.mesh_lod_threshold=.53
	var d=JSON.parse_string(FileAccess.get_file_as_bytes("res://assets/schools/tsukinomori/campus.bw").decompress_dynamic(68000000,FileAccess.COMPRESSION_DEFLATE).get_string_from_utf8())
	var poses=JSON.parse_string(FileAccess.get_file_as_string("res://reports/cameras/tsukinomori.json"))
	var p=Library.new()
	p.set_campus("tsukinomori",null)
	var eye=Camera3D.new()
	world.add_child(eye)
	var env=Environment.new()
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color(.66,.66,.66)
	env.tonemap_mode=Environment.TONE_MAPPER_ACES
	eye.environment=env
	for shot in poses.cameras:
		if shot.id=="08_corridor":
			eye.global_transform=Transform3D(Basis(G.v(shot.basis[0]),G.v(shot.basis[1]),G.v(shot.basis[2])),G.v(shot.origin))
			eye.set_perspective(shot.fov,shot.near,shot.far)
	var banks=[]
	for path in d.banks:
		banks.append_array(load(path).meshes)
	var fixtures=[]
	var l=LampPool.new()
	world.add_child(l)
	l.set_campus("tsukinomori",d.lights,p.lamp_materials)
	p.floor_lights.prepare(d,l)
	print("records ",p.floor_lights._records.size())
	for draw in d.draws:
		var part=draw[4][0][0]
		var aperture=G.xf(draw[4][0][1]).origin
		var tile:bool=draw[1].any(func(i):return d.materials[i][0]=="Checker")
		var level:bool=absf(aperture.y-4.5)<.1 or absf(aperture.y-8.7)<.1
		var floor_or_ceiling:bool=tile and level and absf(aperture.x+20.)<.1 and absf(aperture.z+4.)<.1
		if not floor_or_ceiling and not "F2.A207.BoxLight" in part:continue
		var mesh=banks[int(draw[0])].duplicate(false)
		for i in draw[1].size():
			var label=d.materials[draw[1][i]]
			mesh.surface_set_material(i,p.get_material(label[0],label[1]))
		var node=MeshInstance3D.new()
		node.mesh=mesh
		node.transform=G.xf(draw[4][0][1])
		world.add_child(node)
		if "F2.A207.BoxLight" in part:fixtures.append(node)
	l.tick(eye.global_position,.1,1.,.1,0,true,2,true)
	if fixtures.size()!=9 or p.floor_lights.image==null:
		push_error("Unexpected A207 fixture layout")
		quit(2)
		return
	p.floor_lights.update(eye.position,0.,true)
	print("A207 fixtures ",fixtures.size())
	for k in 5:
		root.use_taa=true
		root.msaa_3d=Viewport.MSAA_DISABLED if k==3 else (Viewport.MSAA_4X if k==4 else Viewport.MSAA_2X)
		env.ssr_enabled=true
		p.get_material("Checker").set_shader_parameter("has_reflectors", k>0)
		if k==2 or k==3:
			l.set_override("room","A207",2 if k==2 else 0)
			l.tick(eye.global_position,.1,1.,.1,0,true,2,true)
			p.floor_lights.update(eye.position,0.,true)
		for j in 18:await RenderingServer.frame_post_draw
		var img=root.get_texture().get_image()
		if img.save_png(ProjectSettings.globalize_path(OUTPUT+"reflect"+str(k)+".png"))!=OK:
			quit(3)
			return
	quit()
