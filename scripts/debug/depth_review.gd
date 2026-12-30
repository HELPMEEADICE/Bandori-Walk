extends Node3D
## Reference points from the last offline scan, scoped to this campus.
var rows:Array=[]
var cursor:=-1
var marker:=MeshInstance3D.new()
var info:=Label.new()
var layer:=CanvasLayer.new()
var crosshair:=Control.new()
var selected:=Vector3.ZERO

func _process(_delta:float):
	if cursor<0:return
	var eye=get_viewport().get_camera_3d()
	crosshair.visible=eye and not eye.is_position_behind(selected)
	if crosshair.visible:crosshair.position=eye.unproject_position(selected)

func _ring():
	crosshair.draw_arc(Vector2.ZERO,15.,0.,TAU,36,Color.BLACK,5.,true)
	crosshair.draw_arc(Vector2.ZERO,15.,0.,TAU,36,Color.ORANGE_RED,3.,true)
	crosshair.draw_circle(Vector2.ZERO,2.,Color.WHITE)

func setup(campus,mode:int):
	var path="res://assets/schools/"+campus.school+"/review.bw"
	if not FileAccess.file_exists(path):return
	var record=JSON.parse_string(FileAccess.get_file_as_string(path))
	if record.hash!=FileAccess.get_sha256(path.get_base_dir()+"/depth.bw"):return
	rows=record.duplicates if mode==20 else record.spots
	var lines=ImmediateMesh.new()
	var mat=StandardMaterial3D.new()
	mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color=Color.ORANGE_RED if mode==19 else Color.CYAN
	marker.mesh=lines
	marker.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(marker)
	add_child(layer)
	layer.layer=1
	layer.add_child(info)
	info.position=Vector2(32,92)
	info.add_theme_font_size_override("font_size",19)
	info.add_theme_constant_override("outline_size",6)
	info.add_theme_color_override("font_outline_color",Color.BLACK)
	layer.add_child(crosshair)
	crosshair.mouse_filter=Control.MOUSE_FILTER_IGNORE
	crosshair.draw.connect(_ring)
	crosshair.visible=false
	if rows.is_empty():return
	lines.surface_begin(Mesh.PRIMITIVE_LINES,mat)
	for row in rows:
		var p=vec(row[2])
		var n=vec(row[3])
		var x=n.cross(Vector3.RIGHT if absf(n.y)>.9 else Vector3.UP).normalized()
		var y=n.cross(x)
		var r=clampf(sqrt(row[4])*.45,.045,1.)
		for i in 24:
			for j in [i,i+1]:
				var angle=TAU*j/24.
				lines.surface_add_vertex(p+(x*cos(angle)+y*sin(angle))*r+n*.003)
		lines.surface_add_vertex(p-n*.12)
		lines.surface_add_vertex(p+n*.12)
	lines.surface_end()

func vec(a)->Vector3:
	return Vector3(a[0],a[1],a[2])

func jump(host):
	if rows.is_empty():return
	cursor=(cursor+1)%rows.size()
	var row=rows[cursor]
	var p=vec(row[2])
	var n=vec(row[3])
	if n.y<-.9:n=-n
	host.set_value("free_camera",true)
	var eye=host.photo.eye
	eye.global_position=p+n*clampf(sqrt(row[4])*1.6,.6,12.)
	eye.look_at(p,Vector3.RIGHT if absf(n.y)>.98 else Vector3.UP)
	selected=p
	info.text="%d/%d  %s  %s\n%s\n%.4f m²  %.3f mm"%[cursor+1,rows.size(),row[0][0],row[1][0],str(p.snapped(Vector3.ONE*.001)),row[4],row[5]*1000.]
	host.overlay.close()
