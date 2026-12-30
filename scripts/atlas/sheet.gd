extends Control
var a
var safe:Rect2
var panel:Rect2
var unit:=1.
var portrait:=false
var inset:=Vector2.ZERO
var buttons:=[]
var hits:=[]
var used:=[]
var dark:bool
var accent:Color
var paper:Color
var ink:Color
var muted:Color
var ground:Color
var palette:Array
var font:Font
var geometry:=Node2D.new()
var paper_frames:=0
var paper_view:SubViewport
var paper_mesh:Node2D
var live_mesh:Node2D
var cached:=[]
var region:=Rect2()

func _ready():
	geometry.show_behind_parent=true
	add_child(geometry)
	geometry.draw.connect(draw_map)
	if OS.has_feature("web"):
		live_mesh=geometry
		paper_view=SubViewport.new()
		paper_view.disable_3d=true
		paper_view.transparent_bg=true
		paper_view.size=Vector2i(640,640)
		paper_view.render_target_update_mode=SubViewport.UPDATE_DISABLED
		add_child(paper_view)
		paper_mesh=Node2D.new()
		paper_view.add_child(paper_mesh)
		paper_mesh.draw.connect(draw_map)


func _process(_delta:float):
	if paper_frames>0:
		paper_frames-=1
		paper_view.render_target_update_mode=SubViewport.UPDATE_ONCE

func screen(v:Vector2)->Vector2:return a.pivot+(v-a.center).rotated(a.angle)*a.zoom
func world(v:Vector2)->Vector2:return a.center+((v-a.pivot)/a.zoom).rotated(-a.angle)
func loc(x,y)->Vector2:return panel.position+inset+Vector2(x,y)*unit

func box(r:Rect2,c:Color,radius:=14.,edge:=Color.TRANSPARENT,shadow:=false):
	draw_style_box(a.ink.box(c,int(radius*unit),0,0,edge,shadow),r)

func text(pos:Vector2,s:String,sz:float,c:Color,width:=330.,align:=HORIZONTAL_ALIGNMENT_LEFT):
	var px:=maxi(10,roundi(sz*unit))
	var len_px:=width*unit
	if font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>len_px:
		while s.length()>1 and font.get_string_size(s+"…",HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>len_px:s=s.left(-1)
		s+="…"
	draw_string(font,pos,s,align,len_px,px,c)

func button(p:Vector2,w:float,h:float,s:String,fn:Callable,active:=false,sz:=15.):
	var r:=Rect2(p,Vector2(w,h)*unit)
	buttons.append([r,fn])
	box(r,accent if active else paper.lerp(accent,.09),10.)
	text(p+Vector2(4,h*.5+sz*.36)*unit,s,sz,Color.WHITE if active else ink,w-8,HORIZONTAL_ALIGNMENT_CENTER)

func pick(pos):
	for h in hits:
		if h[0].has_point(pos):
			a.selected=h[1]
			return
	var shape=a.db.at(world(pos),a.level)
	a.selected={}
	if shape.is_empty() or shape[3]=="":return
	if shape[1]==5:a.selected=a.db.places[shape[3]]
	else:
		var key:String=shape[3]+"_"+str(a.level)
		if a.db.places.has(key):
			a.selected=a.db.places[key]
			return
		var point:=world(pos)
		a.selected={"id":shape[3],"name":a.building(shape[3]),"kind":"building","block":shape[3],"pos":Vector3(point.x,a.db.levels[a.level-1],point.y),"xy":point,"f":a.level}

func _draw():
	if not a or not a.ink or not a.db:return
	font=a.ink.text_font
	dark=a.style==2 or (a.style==0 and (a.game.settings.hour<6 or a.game.settings.hour>=18))
	accent=Color(a.COLORS[a.KEYS.find(a.db.school)])
	paper=Color("1b293f") if dark else Color("fffdfa")
	ink=Color("f0f7ff") if dark else Color("203451")
	muted=ink.lerp(paper,.38)
	ground=Color("182537") if dark else Color("e1eee6")
	palette=[Color("bcdcc0"),Color("fff9ec"),Color("e9cca1"),Color("82b89a"),paper.lerp(accent,.21),paper.lerp(accent,.07),Color("e4ae59"),ink.lerp(accent,.3),Color("45b7c8"),Color("ef8054")]
	if dark:
		for i in [0,1,2,3]:palette[i]=palette[i].lerp(ground,.72)
	buttons.clear()
	hits.clear()
	used.clear()
	var radius:float=size.length()*.66/a.zoom
	var view:=Rect2(a.center-Vector2.ONE*radius,Vector2.ONE*radius*2)
	var detail:=9 if a.zoom>8*unit else (6 if a.zoom>5*unit else 4)
	if a.layers==1:detail=4
	var stamp:=[a.db.school,a.level,detail,dark,a.selected.get("id",""),roundi(log(a.zoom)*5),a.opened]
	var pose:=Transform2D(a.angle,Vector2.ONE*a.zoom,0.,a.pivot-a.center.rotated(a.angle)*a.zoom)
	if paper_view:
		live_mesh.visible=a.opened
		geometry=live_mesh if a.opened else paper_mesh
	if geometry!=paper_mesh:geometry.transform=pose
	if cached!=stamp or not region.encloses(view):
		cached=stamp
		region=view.grow(maxf(8.,radius*.15))
		if geometry==paper_mesh:
			var scale_map:=Vector2(paper_view.size)/region.size
			paper_mesh.transform=Transform2D(0.,scale_map,0.,-region.position*scale_map)
			paper_frames=3
		geometry.queue_redraw()
	if geometry==paper_mesh:
		# Pan/rotate the retained base map. The player and route remain live.
		draw_set_transform_matrix(pose)
		draw_texture_rect(paper_view.get_texture(),region,false)
		draw_set_transform_matrix(Transform2D.IDENTITY)
	if a.db.school==a.live:
		var segment:=PackedVector2Array()
		for v in a.route:
			if a.db.layer(v.y)==a.level:segment.append(screen(Vector2(v.x,v.z)))
			else:
				path_line(segment)
				segment.clear()
		path_line(segment)
		if a.level==a.actual:player()
	if a.layers!=2:
		for p in a.pins.get(a.db.school,{}).values()+a.db.priorities:
			if p.f!=a.level:continue
			if p.kind=="building" and a.zoom>9*unit:continue
			if p.priority>=30 and a.zoom<8*unit:continue
			if p.kind=="gate" and a.db.school==a.live and a.xy.distance_to(p.xy)<3:continue
			if p.priority>=40 and a.zoom<13*unit:continue
			if a.layers==1 and p.priority>20:continue
			marker(p)
	if a.opened:
		toolbar()
		sidebar()
	else:draw_mini()

func path_line(points):
	if points.size()>1:
		draw_polyline(points,paper,8*unit,true)
		draw_polyline(points,Color("009f96"),4.6*unit,true)

func player():
	var pos:=screen(a.xy)
	var dir:float=a.facing+a.angle
	var cam:Camera3D=a.game.player.camera
	var fov:=deg_to_rad(cam.fov)*.5
	if cam.keep_aspect==Camera3D.KEEP_HEIGHT:
		var viewport_size:=get_viewport_rect().size
		fov=atan(tan(fov)*viewport_size.x/viewport_size.y)
	var wedge:=PackedVector2Array([pos])
	for n in 23:wedge.append(pos+Vector2.UP.rotated(dir-fov+2*fov*n/22.)*78*unit)
	draw_colored_polygon(wedge,Color("258aec44"))
	draw_circle(pos,13*unit,Color.WHITE)
	draw_circle(pos,11*unit,Color("1265ae"))
	var pts:=PackedVector2Array()
	for v in [Vector2(0,-13),Vector2(8,8),Vector2(0,4),Vector2(-8,8)]:pts.append(pos+v.rotated(a.heading+a.angle)*unit)
	draw_colored_polygon(pts,Color.WHITE)
	used.append(Rect2(pos-Vector2.ONE*16*unit,Vector2.ONE*32*unit))

func icon(p:Vector2,kind:String,c:Color):
	draw_circle(p,12*unit,paper)
	draw_circle(p,10.5*unit,c)
	var pts:=[-7,-2,0,-6,7,-2,0,2,-7,-2,-5,-1,-5,3,0,5,5,3,5,-1]
	if kind=="building":pts=[-6,6,-6,-4,0,-6,6,-4,6,6,-6,6,-3,6,-3,0,3,0,3,6]
	elif kind in ["astro","class_1a","pin","council"]:pts=[0,-7,2,-2,7,0,2,2,0,7,-2,2,-7,0,-2,-2,0,-7]
	elif kind in ["music","stage","practice","choir","band","ensemble"]:
		pts=[-2,4,-2,-6,5,-4,5,-1,-2,-3]
		draw_circle(p+Vector2(-4,4)*unit,2.8*unit,Color.WHITE)
	elif kind in ["field","gym","tennis","pool","athletics"]:
		draw_arc(p,6*unit,0,TAU,22,Color.WHITE,1.3*unit,true)
		pts=[-4,-4,4,4]
	elif kind in ["stair","stairs"]:pts=[-6,5,-3,5,-3,1,1,1,1,-3,5,-3,5,-6]
	elif kind=="lift":pts=[-5,-2,0,-6,5,-2,0,-6,0,6,-5,2,0,6,5,2]
	elif kind in ["club","photo","theatre","craft","literature","arts","folk","dance"]:pts=[-6,0,-3,-5,3,-5,6,0,3,5,-3,5,-6,0]
	var poly:=PackedVector2Array()
	for i in range(0,pts.size(),2):poly.append(p+Vector2(pts[i],pts[i+1])*unit)
	draw_polyline(poly,Color.WHITE,1.5*unit,true)

func marker(p):
	var pos:=screen(p.xy)
	if not Rect2(Vector2.ZERO,size).grow(-12*unit).has_point(pos):return
	var name_:String=a.label(p)
	var important:bool=p.priority<30
	var w:=minf(168,font.get_string_size(name_,HORIZONTAL_ALIGNMENT_LEFT,-1,int(14*unit)).x/unit+14)
	var badge:bool=important or p.kind in ["stair","lift","stairs"]
	if not a.opened and a.zoom<8*unit:w=0
	if p.kind=="building" and not a.opened:return
	var r:=Rect2(pos+Vector2(-w/2,-12)*unit,Vector2(w,24)*unit)
	if badge:r=Rect2(pos-Vector2(12,12)*unit,Vector2(24+w,24)*unit)
	if not a.opened and (r.position.y<51*unit or r.end.y>(160 if not a.goal.is_empty() else 195)*unit):return
	for other in used:
		if r.intersects(other):return
	used.append(r.grow(3))
	hits.append([r,p])
	var tint:=Color("d95183") if p.kind in ["astro","class_1a","pin"] else accent
	if badge:
		box(r,Color(paper,.92),12)
		icon(pos,p.kind,tint)
	if w>0:text(r.position+Vector2(24 if badge else 0,17)*unit,name_,14,ink,w,HORIZONTAL_ALIGNMENT_CENTER)

func compass(p:Vector2):
	draw_circle(p,23*unit,paper)
	draw_arc(p,20*unit,0,TAU,48,accent,1.4*unit,true)
	text(p+Vector2(-12,5)*unit,"N",14,ink,24,HORIZONTAL_ALIGNMENT_CENTER)
	draw_circle(p+Vector2.UP.rotated(a.angle)*17*unit,3.4*unit,Color("e84c75"))

func draw_mini():
	var zone=a.db.at(a.xy,a.actual)
	var name_:String=a.school(a.live)
	if not zone.is_empty() and zone[3]!="":name_=a.label(a.db.places[zone[3]]) if zone[1]==5 else a.building(zone[3])
	var r:=Rect2(Vector2.ZERO,size)
	var frame=a.ink.box(Color.TRANSPARENT,roundi(24*unit),0,0,paper)
	frame.set_border_width_all(4)
	draw_style_box(frame,r)
	compass(Vector2(32,33)*unit)
	box(Rect2(Vector2(9,198)*unit,Vector2(226,37)*unit),paper,16)
	text(Vector2(19,222)*unit,str(a.actual)+"F",17,accent,32)
	text(Vector2(55,222)*unit,name_,16,ink,169)
	if not a.goal.is_empty():
		var target:Vector2=a.goal.xy
		for point in a.route:
			var v:=Vector2(point.x,point.z)
			target=v
			if screen(v).distance_to(a.pivot)>88*unit:break
		var delta:Vector2=screen(target)-a.pivot
		if not a.route.is_empty() and delta.length()>22*unit:icon(a.pivot+delta.limit_length(86*unit),"pin",Color("e54b80"))
		box(Rect2(Vector2(7,163)*unit,Vector2(230,32)*unit),paper,13)
		var info:String=a.hint if a.route.is_empty() or a.remaining<1. else "%dF   %d m   %s"%[a.goal.f,ceil(a.remaining),a.hint]
		text(Vector2(14,185)*unit,info,14,ink,218)

func toolbar():
	var lower:=Vector2(safe.end.x,panel.position.y-6) if portrait else safe.end
	var p:=lower-Vector2(80,82)*unit
	button(p,58,54,"+",func():a.zoom_at(a.pivot,1.5),false,26)
	button(p-Vector2(0,62)*unit,58,54,"−",func():a.zoom_at(a.pivot,.67),false,26)
	for i in a.db.levels.size():
		button(p-Vector2(0,135+52*i)*unit,58,46,str(i+1)+"F",func():a.level=i+1;a.selected={},a.level==i+1)
	compass(Vector2(safe.end.x-52*unit,safe.position.y+48*unit))
	var bar:=Vector2(safe.position.x+38*unit if portrait else panel.end.x+38*unit,lower.y-40*unit)
	var meters:=pow(10,floor(log(145*unit/a.zoom)/log(10)))
	if meters*a.zoom<29*unit:meters*=5
	elif meters*a.zoom<65*unit:meters*=2
	draw_line(bar,bar+Vector2.RIGHT*a.zoom*meters,ink,3)
	text(bar-Vector2(0,9)*unit,str(int(meters))+" m",15,ink)
	var top:=Vector2(safe.position.x+18*unit if portrait else panel.end.x+18*unit,safe.position.y+24*unit)
	button(top,108,46,a.t("定位|現在地|Locate|내 위치"),func():a.browse(a.live);a.center=a.xy;a.zoom=16.;a.desired=16.)
	button(top+Vector2(118,0)*unit,108,46,a.t("全景|全体|Fit|전체"),a.fit)
	button(top+Vector2(236,0)*unit,125,46,[a.t("全部图层|全表示|All layers|모든 레이어"),a.t("建筑|建物|Buildings|건물"),a.t("隐藏地点|ラベルなし|No labels|이름 숨김")][a.layers],func():a.layers=(a.layers+1)%3)
	button(top+Vector2(371,0)*unit,106,46,[a.t("自动|自動|Auto|자동"),a.t("浅色|ライト|Light|밝게"),a.t("深色|ダーク|Dark|어둡게")][a.style],func():a.style=(a.style+1)%3)
	button(top+Vector2(487,0)*unit,125,46,a.t("跟随朝向|回転|Heading up|방향 고정") if a.follow else a.t("北向固定|北固定|North up|북쪽 고정"),func():a.follow=not a.follow)

func sidebar():
	box(panel,paper,24,Color.TRANSPARENT,true)
	text(loc(20,42),a.t("校园地图|キャンパスマップ|Campus atlas|캠퍼스 지도"),24,ink,270)
	button(loc(642 if portrait else 290,12),46,42,"×",func():a.toggle(false),false,24)
	for i in 3:
		var key=a.KEYS[i]
		button(loc(16+108*i,67),104,42,[a.t("花咲川|花咲川|Hanasakigawa|하나사키가와"),a.t("羽丘|羽丘|Haneoka|하네오카"),a.t("月之森|月ノ森|Tsukinomori|츠키노모리")][i],func():a.browse(key),a.db.school==key,13)
	var end:=panel.size.y/unit
	var y:=end-10 if portrait else end-303
	var count:=maxi(1,int((y-227)/48))
	for i in count:
		var idx:int=a.page*count+i
		if idx>=a.matches_list.size():break
		var p=a.matches_list[idx]
		var row:=loc(16,181+48*i)
		var r:=Rect2(row,Vector2(320,44)*unit)
		buttons.append([r,func():a.choose(p)])
		if a.selected.get("id")==p.id:box(r,paper.lerp(accent,.13),9)
		icon(row+Vector2(18,22)*unit,p.kind,accent)
		text(row+Vector2(39,28)*unit,a.label(p),16,ink,194)
		text(row+Vector2(236,28)*unit,str(p.f)+"F",14,muted,72,HORIZONTAL_ALIGNMENT_RIGHT)
	button(loc(18,y-46),46,36,"‹",func():a.page=maxi(0,a.page-1),false,23)
	button(loc(286,y-46),46,36,"›",func():
		if (a.page+1)*count<a.matches_list.size():a.page+=1,false,23)
	text(loc(70,y-21),"%d / %d"%[a.page+1,maxi(1,ceili(float(a.matches_list.size())/count))],14,muted,210,HORIZONTAL_ALIGNMENT_CENTER)
	if portrait:
		inset.x=352*unit
		y=end-303
	box(Rect2(loc(14,y),Vector2(324,222)*unit),paper.lerp(accent,.07),15)
	var s:Dictionary=a.selected
	text(loc(28,y+28),a.school(a.db.school),15,accent,290)
	if s.is_empty():
		text(loc(28,y+72),a.t("选择地图上的地点|地点を選択|Choose a destination|장소 선택"),20,ink,290)
		text(loc(28,y+114),a.t("右键或长按添加标记|右クリック・長押しでピン|Right-click or hold to pin|우클릭 또는 길게 눌러 핀 추가"),15,muted,290)
		if not a.goal.is_empty() and a.db.school==a.live:button(loc(28,y+164),294,44,a.label(a.goal),func():a.choose(a.goal),true)
	else:
		text(loc(28,y+59),a.label(s),21,ink,290)
		var local:bool=a.db.school==a.live
		var dist:String="  ·  %d m"%roundi(a.foot.distance_to(s.pos)) if local else ""
		if local and s.id==a.goal.get("id") and not a.route.is_empty():dist="  ·  "+a.t("步行|徒歩|Walk|도보")+" %d m"%ceili(a.remaining)
		text(loc(28,y+86),"%s   %dF   %s%s"%[a.building(s.block),s.f,s.id,dist],14,muted,295)
		draw_multiline_string(font,loc(28,y+108),a.note(s),HORIZONTAL_ALIGNMENT_LEFT,290*unit,int(13*unit),3,ink)
		if local:
			var active:bool=a.goal.get("id")==s.id
			var title:String=a.t("停止导航|終了|Stop route|안내 종료") if active else a.t("步行导航|徒歩ルート|Walking route|도보 안내")
			if active and a.route.is_empty():title=a.hint+" ×"
			button(loc(26,y+166),208 if s.kind=="pin" else 296,44,title,a.navigate,true)
		if s.kind=="pin":button(loc(243,y+166),80,44,a.t("删除|削除|Delete|삭제"),func():
			a.pins[a.db.school].erase(s.id)
			if a.goal.get("id")==s.id:a.goal={};a.route.clear()
			a.selected={}
			a.dirty=true)
	button(loc(16,end-66),320,48,a.t("传送至此校校门|この学校の正門へ|Travel to this gate|이 학교 정문으로"),func():
		var key=a.db.school
		a.toggle(false)
		a.game.manager.request(key))
	inset=Vector2.ZERO



func draw_map():
	if cached.is_empty():return
	if geometry==paper_mesh:paper_frames=3
	geometry.draw_rect(region,ground if a.opened else Color(ground,.94))
	var sets:Array=a.db.query(region,a.level,cached[2])
	for i in sets.size():
		for shape in sets[i]:
			var poly:PackedVector2Array=shape[2]
			var c:Color=palette[i]
			if shape[5]=="court":c=Color("5f9c98") if dark else Color("8ec8bb")
			if shape[5]=="sportline":c=Color("b57968") if dark else Color("dfa58d")
			if i==3:
				geometry.draw_circle(poly[0],1.28,c)
				geometry.draw_circle(poly[0]-Vector2(.22,.28),.86,c.lightened(.14))
				continue
			if i==5 and shape[3]==a.selected.get("id",""):c=accent.lightened(.38)
			geometry.draw_colored_polygon(poly,c)
			if i in [5,6,7,8,9]:
				var line:=poly.duplicate()
				line.append(poly[0])
				geometry.draw_polyline(line,accent.lerp(paper,.45) if i==5 else c,clampf(unit/a.zoom,.035,.24),true)
			if i==6:
				var j:=1 if poly[0].distance_to(poly[1])>poly[0].distance_to(poly[3]) else 3
				for n in range(1,8):
					geometry.draw_line(poly[0].lerp(poly[j],n/8.),poly[4-j].lerp(poly[2],n/8.),paper,.055)
