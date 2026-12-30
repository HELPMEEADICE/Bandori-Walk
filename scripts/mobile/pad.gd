extends Control
const Ink=preload("res://scripts/ui/ink.gd")
const TOP=["pause","school","perspective","flashlight","photo","debug","options"]
const GLYPHS={
"pause":[[-5,-10,-5,10],[5,-10,5,10]],
"school":[[-14,-4,0,-12,14,-4,0,3,-14,-4],[-8,0,-8,6,0,10,8,6,8,0],[14,-4,14,7]],
"perspective":[[-14,0,-8,-7,0,-9,8,-7,14,0,8,7,0,9,-8,7,-14,0]],
"flashlight":[[-10,-11,10,-11,10,-6,5,-1,5,12,-5,12,-5,-1,-10,-6,-10,-11],[-9,-6,9,-6]],
"photo":[[-13,-6,-7,-6,-4,-10,4,-10,7,-6,13,-6,13,10,-13,10,-13,-6]],
"options":[[-12,-8,12,-8],[-12,0,12,0],[-12,8,12,8],[-5,-11,-5,-5],[5,-3,5,3],[-3,5,-3,11]],
"debug":[[-7,-8,-14,0,-7,8],[7,-8,14,0,7,8],[3,-11,-3,11]],
"jump":[[-11,0,0,-11,11,0],[0,-10,0,7],[-9,12,9,12]],
"crouch":[[-11,-6,0,5,11,-6],[-11,11,11,11]],
"sprint":[[-11,-9,-2,0,-11,9],[1,-9,10,0,1,9]],
"interact":[[0,-12,12,0,0,12,-12,0,0,-12]],
"door":[[-10,11,-10,-11,7,-11,7,11,-10,11],[1,1,3,1]],
"seat":[[-10,-12,-10,3,10,3,10,11],[-8,3,-8,11]],
"light":[[0,-13,0,-2],[-6,-8,-10,-3,-10,4,-5,10,5,10,10,4,10,-3,6,-8]],
"lift":[[-11,-4,-5,-10,1,-4],[-5,-10,-5,7],[-1,4,5,10,11,4],[5,10,5,-7]],
"window":[[-12,-10,12,-10,12,10,-12,10,-12,-10],[0,-10,0,10]],
"curtain":[[-13,-10,13,-10],[-10,-9,-10,11,-3,11,-7,2,-1,-10],[10,-9,10,11,3,11,7,2,1,-10]]}
var owner_input:Node
var cfg:Dictionary
var home:=Vector2.ZERO
var radius:=125.
var unit:=1.
var points:Dictionary={}
var knob:=Vector2.ZERO
var area:Rect2
var active:=false
var context:=""

func setup(manager:Node)->void:
	owner_input=manager
	cfg=manager.cfg
	mouse_filter=MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)

func arrange()->void:
	area=owner_input.safe_rect()
	unit=minf(area.size.x/1030.,area.size.y/900.)
	radius=cfg.stick_radius*unit
	home=area.position+Vector2(233.*unit,area.size.y-222.*unit)
	points.clear()
	for i in TOP.size():points[TOP[i]]=area.position+Vector2(78.+i*121.,78.)*unit
	var offsets:={"jump":Vector2(108,165),"crouch":Vector2(257,105),"sprint":Vector2(114,329),"interact":Vector2(274,273),"shot":Vector2(122,493),"rise":Vector2(279,435)}
	for key in offsets:
		points[key]=area.end-offsets[key]*unit
	if cfg.touch_left:
		home.x=area.get_center().x*2.-home.x
		for key in points:points[key].x=area.get_center().x*2.-points[key].x
	for key in points:
		var pos=cfg.touch_layout.get(layout_key(key))
		if pos is Vector2 and pos.is_finite():points[key]=bounded(key,area.position+pos*area.size)
	knob=home
	queue_redraw()

func layout_key(key:String)->String:
	return str(area.size.y>area.size.x,cfg.touch_left,key)

func bounded(key:String,p:Vector2)->Vector2:
	var inset:=Vector2.ONE*(button_radius(key)+5.)
	return p.clamp(area.position+inset,area.end-inset)

func place(key:String,p:Vector2)->void:
	var target:=bounded(key,p)
	for other in points:
		if key!=other and target.distance_to(points[other])<button_radius(key)+button_radius(other):return
	points[key]=target
	cfg.touch_layout[layout_key(key)]=(points[key]-area.position)/area.size
	owner_input.host.preferences.mark()

func button_radius(key:String)->float:
	return unit*cfg.touch_size*(46. if key in TOP else (68. if key in ["jump","shot"] else 56.))

func shown(key:String)->bool:
	if owner_input.editing:return true
	if key=="rise":return owner_input.host.player.seating and owner_input.host.player.seating.state=="Seated"
	if key=="shot":return owner_input.host.photo.enabled
	if key=="interact":return context not in ["","ACTION_RISE"] and not owner_input.host.photo.enabled
	return true

func hit(p:Vector2)->String:
	for key in points:
		if shown(key) and p.distance_to(points[key])<=button_radius(key)*1.1:return key
	return ""

func animate(dt:float)->void:
	active=owner_input.held("move")
	var goal:Vector2=home
	if active:
		for t in owner_input.fingers.values():
			if t.role=="move":goal=owner_input.base+(t.p-owner_input.origin).limit_length(radius)
	knob=knob.lerp(goal,1.-exp(-26.*dt))
	context=owner_input.host.overlay._prompt_key
	queue_redraw()

func icon(key:String,p:Vector2,k:float,color:Color)->void:
	for line in GLYPHS.get(key,[]):
		var path:=PackedVector2Array()
		for i in range(0,line.size(),2):path.append(p+Vector2(line[i],line[i+1])*k)
		draw_polyline(path,color,2.25*k,true)
	if key in ["photo","perspective","shot","interact"]:
		draw_circle(p,(9. if key=="shot" else 4.5)*k,color,key!="photo",2.*k if key=="photo" else -1.,true)

func _draw()->void:
	if not owner_input:return
	var c:Vector2=owner_input.base if active else home
	var tint:=Ink.GOLD if owner_input.running() else Ink.MINT
	modulate.a=cfg.touch_alpha
	draw_circle(c,radius,Color(Ink.INK,.32),true,-1,true)
	draw_arc(c,radius,0.,TAU,72,Color(Color.WHITE,.58),2.*unit,true)
	draw_arc(c,radius+8.*unit,-2.09,-1.05,28,tint,5.*unit,true)
	for i in 4:
		var d:=Vector2.RIGHT.rotated(i*PI*.5)
		draw_line(c+d*radius*.75,c+d*radius*.88,Color(Color.WHITE,.65),4.*unit,true)
	draw_circle(knob,radius*.41,Color(tint if active else Color.WHITE,.64),true,-1,true)
	draw_arc(knob,radius*.46,0.,TAU,48,Color.WHITE,2.*unit,true)
	for key in points:
		if not shown(key):continue
		var r:=button_radius(key)
		var p:Vector2=points[key]
		var on:bool=owner_input.held(key) or (key=="sprint" and owner_input.running()) or (key=="photo" and owner_input.host.photo.enabled) or (key=="flashlight" and owner_input.host.player.torch.visible) or (key=="options" and owner_input.editing)
		var col:=Ink.GOLD if on else (Ink.MINT if key=="interact" else Color.WHITE)
		draw_circle(p,r,Color(Ink.INK,.76 if on else .52),true,-1,true)
		draw_arc(p,r,0,TAU,48,Color(col,.93 if on else .58),2.6*unit,true)
		var symbol:String="jump" if key=="rise" else key
		if key=="interact":
			symbol="lift"
			for kind in ["door","curtain","window","light","seat","sit","rise"]:
				if kind.to_upper() in context:symbol={"sit":"seat","rise":"jump"}.get(kind,kind)
		icon(symbol,p,r/23.,col)
		if key=="rise":
			var font:Font=owner_input.host.overlay.skin.text_font
			draw_string(font,p+Vector2(-2.*r,r+25.*unit),tr("ACTION_RISE"),HORIZONTAL_ALIGNMENT_CENTER,4.*r,int(23.*unit),Color.WHITE)
