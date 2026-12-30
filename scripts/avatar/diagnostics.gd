extends Control
var director:Node
var camera:Camera3D
const PATH:=Color("76ffd2")
const CLIP:=Color("ffb456")
const BONES:=Color("caf1ff")
const ANCHOR:=Color("ff688b")

func _process(_dt:float)->void:
	visible=director.cfg.mm_debug and director.model!=null and director.body.active and director.blend>.85
	if visible:queue_redraw()

func segment(a:Vector3,b:Vector3,color:Color,width:=2.)->void:
	if camera.is_position_behind(a) or camera.is_position_behind(b):return
	var p:=camera.unproject_position(a)
	var q:=camera.unproject_position(b)
	draw_line(p,q,Color(0.,.03,.09,.68),width+2.,true)
	draw_line(p,q,color,width,true)
	draw_circle(q,width*1.4,color)

func _draw()->void:
	if not director.model:return
	camera=get_viewport().get_camera_3d()
	if not camera:return
	var sk:Skeleton3D=director.model.skeleton
	for id in director.model.bones.values():
		var parent:=sk.get_bone_parent(id)
		if parent<0:continue
		segment(sk.global_transform*sk.get_bone_global_pose(parent).origin,sk.global_transform*sk.get_bone_global_pose(id).origin,BONES,1.5)
	for k in 2:
		var p:Vector3=director.rig.targets[k]
		var color:=ANCHOR if director.rig.locked[k] else CLIP
		segment(p-Vector3.RIGHT*.07,p+Vector3.RIGHT*.07,color)
		segment(p-Vector3.UP*.07,p+Vector3.UP*.07,color)
		var last:Vector3=director.model.global_position+Vector3.UP*.035
		for step in (director.mm.predicted if k==0 else director.mm.matched):
			var next:Vector3=director.model.to_global(step)+Vector3.UP*.035
			segment(last,next,PATH if k==0 else CLIP,3.)
			last=next
	var mm=director.mm
	var msg:="%s    #%d    %.3f    %d µs    %s    L %d   R %d"%[str(mm.clip.get("content","idle")),mm.frame,mm.cost,mm.last_us,str(mm.candidates),int(director.rig.locked[0]),int(director.rig.locked[1])]
	var font:=get_theme_default_font()
	var width:=font.get_string_size(msg,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x
	draw_rect(Rect2(size.x-width-50,18,width+30,42),Color(.03,.07,.14,.83))
	draw_string(font,Vector2(size.x-width-35,45),msg,HORIZONTAL_ALIGNMENT_LEFT,-1,17,BONES)
