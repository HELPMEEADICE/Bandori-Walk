extends CanvasLayer
const Catalog=preload("res://scripts/atlas/catalog.gd")
const Ink=preload("res://scripts/ui/ink.gd")
const KEYS=["hanasakigawa","haneoka","tsukinomori"]
const COLORS=["de537c","2884b4","8666bc"]
var game
var sheet:=preload("res://scripts/atlas/sheet.gd").new()
var search:=LineEdit.new()
var mask:=Control.new()
var shadow:=Control.new()
var mask_rect:=Rect2()
var ink
var locale:=""
var lang:=0
var cache:={}
var db
var live:=""
var opened:=false
var cursor_free:=false
var level:=1
var actual:=1
var heading:=0.
var facing:=0.
var foot:=Vector3.ZERO
var xy:=Vector2.ZERO
var center:=Vector2.ZERO
var zoom:=1.
var desired:=1.
var anchor:=Vector2.ZERO
var velocity:=Vector2.ZERO
var angle:=0.
var follow:=false
var style:=0
var layers:=0
var selected:={}
var pins:={}
var goal:={}
var route:=PackedVector3Array()
var remaining:=0.
var hint:=""
var last:=Vector3.INF
var contacts:={}
var moved:=false
var pressed_at:=0
var previous_tap:=0
var tap_pos:=Vector2.ZERO
var start_pos:=Vector2.ZERO
var long_done:=false
var page:=0
var timer:=0.
var pivot:=Vector2.ZERO
var matches_list:=[]
var dirty:=true
var state:=[]

func setup(host):
	game=host
	layer=94
	process_mode=Node.PROCESS_MODE_ALWAYS
	sheet.a=self
	sheet.clip_contents=true
	add_child(shadow)
	add_child(mask)
	mask.add_child(sheet)
	mask.mouse_filter=Control.MOUSE_FILTER_IGNORE
	shadow.mouse_filter=Control.MOUSE_FILTER_IGNORE
	mask.draw.connect(func():
		if not opened and ink:mask.draw_style_box(ink.box(Color.WHITE,roundi(24*sheet.unit)),sheet.get_rect()))
	shadow.draw.connect(func():
		if not opened and ink:shadow.draw_style_box(ink.box(Color("12203655"),roundi(24*sheet.unit),0,0,Color.TRANSPARENT,true),sheet.get_rect()))
	add_child(search)
	search.visible=false
	search.text_changed.connect(func(_v):page=0;dirty=true)
	search.text_submitted.connect(func(_v):
		if matches_list.size():choose(matches_list[0])
		search.release_focus())
	sheet.mouse_filter=Control.MOUSE_FILTER_IGNORE
	visible=false

func t(s:String)->String:return s.split("|")[lang]
func label(p:Dictionary)->String:
	if p.kind=="building":return building(p.block)
	if p.has("names"):return p.names[lang]
	if p.kind=="pin":return t("标记|ピン|Pin|핀")+" "+p.id.substr(1)
	return tr(p.name) if p.name.begins_with("PLACE_") else p.name
func school(key:String)->String:return tr("SCHOOL_"+key.to_upper())
func building(id:String)->String:
	var code:String=db.school+id
	var labels={
		"hanasakigawaM":"高中部|高等部|Senior wing|고등부","hanasakigawaN":"初中部|中等部|Junior wing|중등부","hanasakigawaE":"连通楼|連絡棟|Link wing|연결동",
		"haneokaC":"部活栋|部室棟|Club building|동아리동","haneokaS":"主教学楼|本館|Main building|본관","haneokaW":"西翼|西棟|West wing|서관","haneokaE":"东翼|東棟|East wing|동관",
		"tsukinomoriA":"本馆|本館|Main hall|본관","tsukinomoriB":"北教学楼|北棟|North wing|북관","tsukinomoriW":"西教学楼|西棟|West wing|서관","tsukinomoriM":"音乐楼|音楽棟|Music wing|음악관"}
	if labels.has(code):return t(labels[code])
	var tags={"Gym":"GYM","Hall":"HALL","Dining":"CAFETERIA","Pool":"POOL","Club":"CLUB","Kyudo":"ARCHERY","Bridge":"BRIDGE","Entry":"ENTRANCE","G":"GYM","H":"HALL","D":"CAFETERIA","P":"POOL"}
	if tags.has(id):return tr("PLACE_"+tags[id])
	return id+" "+t("栋|棟|wing|동") if id.length()==1 else id
func note(p)->String:
	if db.school=="haneoka":
		match p.id:
			"C2-A":return t("天文部活动室。图册 10、19 页推定在二楼北廊西端。|天文部の部室。図集10・19頁では2階北廊下の西端と推定。|Astronomy club. Atlas pp. 10, 19 suggest the west end of the north corridor.|천문부실. 도면 10, 19쪽에서 2층 북쪽 복도 서단으로 추정.")
			"W5-A":return t("高松灯与千早爱音同班。图册 27 页采用现代学年，五楼为推定。|高松燈と千早愛音のクラス。図集27頁、現代の配置。5階は推定。|Tomori Takamatsu and Anon Chihaya share this class. Fifth floor inferred, atlas p. 27.|타카마츠 토모리와 치하야 아논의 학급. 도면 27쪽, 5층은 추정.")
			"S2-B":return t("学生会办公。图册 27 页记录日菜与羽泽的任职。|生徒会室。図集27頁に日菜と羽沢の役職を記載。|Council office. Atlas p. 27 records Hina and Hazawa’s roles.|학생회실. 도면 27쪽에 히나와 하자와의 직책이 기록됨.")
	if db.school=="tsukinomori":
		match p.id:
			"M204":return t("Morfonica 相关的正式音乐教室。图册 3、11 页注明楼址推定。|Morfonica ゆかりの音楽室。図集3・11頁、配置は推定。|Morfonica’s music room. Building inferred, atlas pp. 3, 11.|Morfonica 관련 음악실. 도면 3, 11쪽, 건물 위치는 추정.")
			"B207":return t("Morfonica 早期借用空教室存放乐器。图册 10 页选址推定。|Morfonica が初期に楽器を置いた空き教室。図集10頁、位置は推定。|Morfonica stored instruments in a spare room. Placement inferred, atlas p. 10.|Morfonica 초기에 악기를 둔 빈 교실. 도면 10쪽, 위치 추정.")
			"A302":return t("真白、透子和瑠唯所在的 2-A。图册 9 页，楼层为设计补全。|ましろ・透子・瑠唯の2-A。図集9頁、階は推定。|Mashiro, Toko and Rui’s 2-A. Floor inferred, atlas p. 9.|마시로, 토코, 루이의 2-A. 도면 9쪽, 층은 추정.")
			"A202":return t("爽世与睦所在的高一 A 班。图册 9 页，楼层为设计补全。|そよと睦の高1-A。図集9頁、階は推定。|Soyo and Mutsumi’s 1-A. Floor inferred, atlas p. 9.|소요와 무츠미의 1-A. 도면 9쪽, 층은 추정.")
			"gate":return t("图册 3 页记录祥子的 CRYCHIC 回忆与月之森有关，未指明具体房间。|図集3頁、祥子のCRYCHICの回想は月ノ森。部屋は未特定。|Atlas p. 3 links Sakiko’s CRYCHIC memories to this school. Room unknown.|도면 3쪽, 사키코의 CRYCHIC 회상과 관련된 학교. 교실 미상.")
	if db.school=="hanasakigawa" and p.id=="M2-450":return t("图册 3 页在 1-A 原教室内安排一年级文化祭布置。|図集3頁、文化祭の装飾は1-A教室内。|Atlas p. 3 places the festival decorations in classroom 1-A.|도면 3쪽에서 문화제 장식을 1-A 교실에 배치.")
	if p.kind=="pin":return t("本次漫游的标记|今回のピン|Session pin|이번 탐색의 핀")
	return t("模型位置 · 布局含推定|モデル位置・配置は推定を含む|Model position · layout partly inferred|모델 위치 · 배치 일부 추정")+"  "+", ".join(p.get("refs",[]))

func browse(key:String):
	if OS.has_feature("web") and not FileAccess.file_exists("res://assets/schools/"+key+"/atlas.bw"):
		if not await preload("res://scripts/core/web_asset_manager.gd").fetch(get_tree(),key+"/map"):return
		if not opened:return
	if OS.has_feature("web"):
		for old in cache.keys():
			if old!=key and old!=live:
				cache.erase(old)
				preload("res://scripts/core/web_asset_manager.gd").host().drop(old+"/map")
	if not cache.has(key):cache[key]=Catalog.new(key)
	db=cache[key]
	level=actual if key==live else 1
	selected={}
	page=0
	search.clear()
	dirty=true
	fit()

func safe_width():return sheet.size.x-sheet.panel.end.x-150

func fit():
	center=db.bounds.get_center()
	var space:Vector2=Vector2(sheet.size.x-170*sheet.unit,sheet.panel.position.y-160*sheet.unit) if sheet.portrait else Vector2(safe_width(),sheet.size.y-154)
	zoom=maxf(.5,minf(space.x/db.bounds.size.x,space.y/db.bounds.size.y))
	desired=zoom
	angle=0
	velocity=Vector2.ZERO

func layout():
	var safe:Rect2=game.controls.safe_rect()
	if safe!=sheet.safe:contacts.clear()
	sheet.portrait=opened and safe.size.y>safe.size.x*1.28
	var ui_factor:float=(safe.size.x-44)/704 if sheet.portrait else minf(1.,(safe.size.x-48)/1080.)
	if opened:
		sheet.position=Vector2.ZERO
		sheet.size=game.get_viewport().get_visible_rect().size
		sheet.panel=Rect2(safe.position+Vector2(22,22),Vector2(352*ui_factor,minf(safe.size.y-44,824*ui_factor)))
		if sheet.portrait:
			sheet.panel=Rect2(Vector2(safe.position.x+22,safe.end.y-22-390*ui_factor),Vector2(704,390)*ui_factor)
		search.position=sheet.panel.position+Vector2(18,124)*ui_factor
		search.add_theme_font_size_override("font_size",roundi(16*ui_factor))
		search.size=Vector2(316,44)*ui_factor
		pivot=Vector2((sheet.panel.end.x+safe.end.x)/2,safe.get_center().y)
		if sheet.portrait:pivot=Vector2(safe.get_center().x,(sheet.panel.position.y+safe.position.y+60*ui_factor)/2)
		sheet.unit=ui_factor
	else:
		var side:float=244. if not game.controls.touch else maxf(224.,(300. if safe.size.y>safe.size.x else 240.)*game.controls.hud.unit)
		sheet.size=Vector2.ONE*side
		sheet.position=Vector2(safe.end.x-side-28,safe.position.y+26)
		if game.controls.touch:
			var hud=game.controls.hud
			for key in hud.points:
				if Rect2(sheet.position,sheet.size).grow(hud.button_radius(key)).has_point(hud.points[key]):
					sheet.position.y=maxf(sheet.position.y,hud.points[key].y+hud.button_radius(key)+10)
		pivot=sheet.size/2
		sheet.unit=side/244.
	sheet.safe=safe
	if mask_rect!=sheet.get_rect():
		mask_rect=sheet.get_rect()
		mask.clip_children=CanvasItem.CLIP_CHILDREN_DISABLED if opened else CanvasItem.CLIP_CHILDREN_ONLY
		mask.queue_redraw()
		shadow.queue_redraw()

func cancel_pointer()->void:
	# Alt/button releases may be delivered to another window. Never depend
	# on a visible minimap or a process frame to release this input state.
	cursor_free=false
	contacts.clear()
	velocity=Vector2.ZERO

func toggle(on:bool):
	cancel_pointer()
	opened=on
	search.visible=on
	game._input_mode()
	layout()
	browse(live)
	if not on:
		search.release_focus()
		center=xy
		zoom=7
		desired=7
	elif not goal.is_empty():selected=goal
	state.clear()
	sheet.queue_redraw()

func choose(p):
	selected=p
	level=int(p.f)
	center=p.xy
	zoom=21.
	desired=zoom
	velocity=Vector2.ZERO
	search.release_focus()
	dirty=true

func pin(at:Vector2):
	var pos:=sheet.world(at)
	if not db.bounds.has_point(pos):return
	var id:="*"+str(Time.get_ticks_msec())
	var p:={"id":id,"name":"","kind":"pin","block":"","xy":pos,"f":level,"pos":Vector3(pos.x,db.levels[level-1],pos.y),"priority":0}
	pins.get_or_add(db.school,{} )[id]=p
	selected=p
	dirty=true

func refresh_list():
	matches_list=[]
	var term:=search.text.strip_edges().to_lower()
	var list:Array=pins.get(db.school,{}).values()+db.priorities
	for p in list:
		var words:String=p.id+" "+label(p)+" "+building(p.block)+" "+str(p.get("names",[]))+" "+note(p)
		if term.is_empty() or term in words.to_lower():matches_list.append(p)
	dirty=false

func navigate():
	if not goal.is_empty() and goal.id==selected.id:
		goal={}
		route.clear()
		hint=""
		return
	goal=selected
	last=Vector3.INF
	replan()
	if not route.is_empty():toggle(false)

func replan():
	last=foot
	route=cache[live].route(foot,goal)
	remaining=0
	hint=""
	if route.is_empty():
		hint=t("无可用步行路线|経路なし|No walkable route|경로 없음")
		return
	for i in range(1,route.size()):
		var dy:=route[i].y-route[i-1].y
		if absf(dy)>2:
			if hint=="":
				# Consecutive edges in one shaft form a single ride.
				var stop:=i
				while stop+1<route.size() and is_equal_approx(route[stop+1].x,route[i].x) and is_equal_approx(route[stop+1].z,route[i].z):
					stop+=1
				hint=tr("PLACE_LIFT")+" → "+str(cache[live].layer(route[stop].y))+"F"
			continue
		remaining+=route[i].distance_to(route[i-1])
		if hint=="" and absf(route[i].y-foot.y)>.75:hint=tr("PLACE_STAIRS")+(" ↑" if route[i].y>foot.y else " ↓")
	if remaining<1.0 and actual==int(goal.f):
		hint=t("已到达|到着|Arrived|도착")

func zoom_at(pos:Vector2,factor:float):
	anchor=pos
	desired=clampf(desired*factor,.65,115.)
	velocity=Vector2.ZERO

func _process(dt):
	if game.manager.loading or not is_instance_valid(game.manager.current):
		visible=false
		return
	if live!=game.manager.current.school:
		live=game.manager.current.school
		actual=1
		goal={}
		route.clear()
		toggle(false)
	visible=opened or (game.player.input_enabled and game.settings.hud and not game.photo.enabled and not game.controls.editing and not game.controls.panel)
	if not visible:return
	if locale!=game.settings.language:
		locale=game.settings.language
		lang=maxi(0,["zh_CN","ja","en","ko"].find(locale))
		ink=Ink.new(locale,1.)
		search.theme=ink.theme
		search.placeholder_text=t("搜索地点或房号|場所・教室を検索|Search places or rooms|장소 또는 교실 검색")
		dirty=true
	layout()
	foot=game.player.global_position
	xy=Vector2(foot.x,foot.z)
	actual=cache[live].layer(foot.y,actual)
	var dir:Vector3=-game.player.camera.global_basis.z
	facing=Vector2(dir.x,dir.z).angle()+PI/2
	heading=-game.player.rotation.y
	if not goal.is_empty() and (foot.distance_to(last)>.65 or (remaining<2. and foot.distance_to(last)>.12)):
		var cars=game.manager.current.lifts
		if is_instance_valid(cars) and cars.debug_info(foot).get("passenger",false):
			# No walking cell inside a moving cabin. Resume on the landing.
			last=Vector3.INF
			if not hint.begins_with(tr("PLACE_LIFT")):hint=tr("PLACE_LIFT")+" → "+str(goal.f)+"F"
		else:replan()
	if opened:
		if dirty:refresh_list()
		if contacts.size()==1 and not moved and not long_done and Time.get_ticks_msec()-pressed_at>550:
			pin(start_pos)
			long_done=true
		var world_anchor:=sheet.world(anchor)
		zoom=lerpf(zoom,desired,1-exp(-15*dt))
		center+=world_anchor-sheet.world(anchor)
		if contacts.is_empty():
			center+=velocity*dt
			velocity*=exp(-7*dt)
		var low:Vector2=db.bounds.position
		if db.school=="hanasakigawa":low.y=-194
		center=center.clamp(low,db.bounds.end)
	else:
		level=actual
		var inside:bool=not db.at(xy,actual).is_empty()
		zoom=lerpf(zoom,(11. if inside else 4.)*sheet.unit,1-exp(-6*dt))
		center=xy if center.distance_to(xy)>12 else center.lerp(xy,1-exp(-14*dt))
		angle=lerp_angle(angle,-heading if follow else 0.,1-exp(-10*dt))
	timer-=dt
	if timer<=0 or opened:
		timer=.033
		var next:=[db.school,level,actual,center,angle,zoom,facing,heading,xy,style,layers,follow,selected.get("id"),page,locale,search.text,goal.get("id"),last,mask_rect,game.settings.hour<6 or game.settings.hour>=18]
		if state!=next:
			state=next
			sheet.queue_redraw()

func pointer(e)->bool:
	if cursor_free and e is InputEventKey and e.keycode==KEY_ALT and not e.pressed:
		cursor_free=false
		game._input_mode()
		return true
	if game.manager.loading or not db or (not opened and (game.overlay.is_open() or not game.player.input_enabled or game.controls.editing or game.controls.panel)):return false
	if e is InputEventKey and e.keycode==KEY_ALT and e.pressed and not e.echo and not opened and not game.controls.touch:
		cursor_free=true
		Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
		return true
	if e is InputEventKey and e.pressed and not e.echo:
		if (e.keycode==KEY_M and not search.has_focus()) or (opened and e.keycode==KEY_ESCAPE):
			toggle(not opened)
			return true
	if not (e is InputEventScreenTouch or e is InputEventScreenDrag or e is InputEventMouseButton or e is InputEventMouseMotion):return false
	var pos:Vector2=e.position
	var touch:bool=e is InputEventScreenTouch or e is InputEventScreenDrag
	var id:int=e.index if touch else -1
	var motion:bool=e is InputEventScreenDrag or e is InputEventMouseMotion
	if not opened:
		if visible and not motion and e.pressed and sheet.get_rect().has_point(pos) and (touch or e.button_index==MOUSE_BUTTON_LEFT):
			toggle(true)
			return true
		return cursor_free and not touch
	if not touch and (e.device==InputEvent.DEVICE_ID_EMULATION or Input.emulate_touch_from_mouse):return false
	if e is InputEventScreenTouch and e.canceled:
		contacts.clear()
		return true
	if not contacts.has(id) and search.get_rect().has_point(pos):return false
	if motion:
		if not contacts.has(id):return false
		var old:Vector2=contacts[id]
		contacts[id]=pos
		if contacts.size()==2:
			var other:Vector2=contacts[contacts.keys()[1] if contacts.keys()[0]==id else contacts.keys()[0]]
			zoom_at((pos+other)/2,pos.distance_to(other)/maxf(1,old.distance_to(other)))
			moved=true
		elif pos.distance_to(start_pos)>5 or moved:
			moved=true
			center-=(pos-old)/zoom
			velocity=-(pos-old)*24/zoom
		return true
	if e.pressed:
		search.release_focus()
		if not touch and e.button_index in [4,5]:
			zoom_at(pos,1.4 if e.button_index==4 else 1/1.4)
			return true
		if not touch and e.button_index==2:
			pin(pos)
			return true
		for hit in sheet.buttons:
			if hit[0].has_point(pos):
				hit[1].call()
				return true
		if sheet.panel.has_point(pos):return true
		contacts[id]=pos
		start_pos=pos
		moved=contacts.size()>1
		pressed_at=Time.get_ticks_msec()
		long_done=false
		velocity=Vector2.ZERO
	elif contacts.has(id):
		contacts.erase(id)
		if not moved and not long_done:
			if Time.get_ticks_msec()-previous_tap<320 and tap_pos.distance_to(pos)<32:zoom_at(pos,2)
			else:sheet.pick(pos)
			previous_tap=Time.get_ticks_msec()
			tap_pos=pos
	return true
