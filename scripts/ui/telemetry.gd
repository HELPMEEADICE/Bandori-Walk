extends Control
## Last 240 main-loop intervals. Page map faces north, cone follows camera yaw.
const Ink=preload("ink.gd")
var game:Node
var skin:Ink
var wait:=0.

func setup(host:Node,style:Ink)->void:
	game=host
	skin=style
	custom_minimum_size.y=style.px(134)
	mouse_filter=MOUSE_FILTER_IGNORE

func _process(dt:float)->void:
	wait-=dt
	if wait<=0. and is_visible_in_tree():
		wait=.12
		queue_redraw()

func _draw()->void:
	if not game or game.manager.loading:return
	var u:=skin.u
	var h:=size.y-28*u
	var w:=size.x-h-8*u
	var center:=Vector2(size.x-h*.5,h*.5)
	draw_rect(Rect2(0,0,w,h),Ink.INSET)
	draw_rect(Rect2(w+8*u,0,h,h),Ink.INSET)
	var logbook:PackedFloat32Array=game.intervals
	var samples:=logbook.duplicate()
	samples.sort()
	var n:=samples.size()
	if n>1:
		var p95:=samples[ceili(n*.95)-1]
		var p99:=samples[ceili(n*.99)-1]
		var top:=maxf(24.,p99*1.3)
		var label:="P95 %.1f    P99 %.1f ms"%[p95,p99]
		draw_string(skin.text_font,Vector2(9,17)*u,label,HORIZONTAL_ALIGNMENT_LEFT,w-12*u,skin.px(12),Ink.SOFT)
		var y:=h-(h-26*u)*16.667/top
		draw_dashed_line(Vector2(0,y),Vector2(w,y),Ink.GOLD,u,4*u)
		var pts:=PackedVector2Array()
		for j in n:
			var v:=logbook[(game.cursor+j)%n]
			pts.append(Vector2(w*j/(n-1),h-(h-26*u)*minf(1.,v/top)))
		draw_polyline(pts,Ink.MINT,1.4*u,true)
	var campus=game.manager.current
	var cam:=get_viewport().get_camera_3d()
	if not campus or not cam or not campus.stream:return
	var f:=-cam.global_basis.z
	var yaw:=Vector2(f.x,f.z).angle()
	var hfov:=atan(tan(deg_to_rad(cam.fov)*.5)*get_viewport_rect().size.aspect())
	var cone:=PackedVector2Array([center])
	for i in 13:cone.append(center+Vector2.from_angle(yaw+hfov*(i/6.-1))*h*.48)
	draw_colored_polygon(cone,Color("87bbfb26"))
	for p in campus.stream.pages:
		var rel:Vector3=p.center-cam.global_position
		var offset:=Vector2(rel.x,rel.z)*h/260.
		if maxf(absf(offset.x),absf(offset.y))>h*.48:continue
		var col:=Ink.MUTED
		if p.stage==3:col=Ink.MINT if p.refs else Ink.BLUE
		elif p.stage>0:col=Ink.GOLD
		draw_circle(center+offset,1.7*u,col)
	draw_circle(center,3*u,Ink.TEXT)
	draw_string(skin.text_font,Vector2(0,h+18*u),tr("STREAM_KEY"),HORIZONTAL_ALIGNMENT_LEFT,size.x,skin.px(12),Ink.SOFT)
