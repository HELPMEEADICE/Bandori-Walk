extends Node
var host
var a
var prefix="atlas"
func frames(n):
	for i in n:await get_tree().process_frame
func shot(tag):
	await frames(9)
	await RenderingServer.frame_post_draw
	var img=get_viewport().get_texture().get_image()
	print("SHOT ",tag," ",img.get_size()," ",img.save_png("res://reports/atlas/"+prefix+"_"+tag+".png"))
func key(k):
	var e=InputEventKey.new()
	e.keycode=k
	e.pressed=true
	get_viewport().push_input(e,true)
	e.pressed=false
	get_viewport().push_input(e,true)
func touch(i,p,state):
	var e
	if state==2:e=InputEventScreenDrag.new()
	else:
		e=InputEventScreenTouch.new()
		e.pressed=state==1
	e.position=p
	e.index=i
	get_viewport().push_input(e,true)

func gestures():
	var point=a.pivot
	var initial=a.zoom
	touch(2,point,1)
	touch(3,point+Vector2(80,0),1)
	touch(3,point+Vector2(160,0),2)
	touch(3,point+Vector2(160,0),0)
	touch(2,point,0)
	await frames(15)
	print("PINCH ",initial," -> ",a.zoom)
	touch(5,point,1)
	await get_tree().create_timer(.7).timeout
	touch(5,point,0)
	print("PIN ",a.selected.get("kind"))
	touch(6,point,1)
	touch(6,point+Vector2(44,0),2)
	touch(6,point+Vector2(44,0),0)
	print("PAN ",a.velocity)
	a.pins.clear()
	a.dirty=true
	a.browse("haneoka")
	await frames(5)
	print("REMOTE ",a.live," ",a.db.school)
	a.search.text="Astronomy"
	a.refresh_list()
	print("SEARCH ",a.matches_list[0].id)
	a.browse(a.live)
	await frames(5)

func start(game):
	host=game
	if RenderingServer.get_current_rendering_method()=="mobile":prefix="mobile"
	a=host.atlas
	await host.manager.finished
	host.set_value("audio_mode",4)
	host.set_value("hour",14.)
	host.set_value("weather",0)
	host.atmosphere.force_update()
	await frames(28)
	for k in a.KEYS:
		if k!=a.live:
			host.manager.request(k)
			await host.manager.finished
			await frames(22)
		await shot(k+"_mini")
		if k=="tsukinomori":
			var click=InputEventMouseButton.new()
			click.button_index=MOUSE_BUTTON_LEFT
			click.position=a.sheet.get_rect().get_center()
			click.pressed=true
			get_viewport().push_input(click,true)
		else:key(KEY_M)
		await frames(5)
		print("OPEN ",a.opened," ",a.live," ",a.foot," ",a.heading," ",a.facing)
		if not a.opened:a.toggle(true)
		await shot(k)
		if k=="hanasakigawa":await gestures()
		var point=a.pivot+Vector2(126,-99)
		print("ROUNDTRIP ",a.sheet.screen(a.sheet.world(point)).distance_to(point))
		var count=0
		var missing=[]
		for p in a.db.places.values():
			var path=a.db.route(a.foot,p)
			if path.size():count+=1
			else:missing.append(p.id)
		print("COVER ",k," ",count,"/",a.db.places.size()," ",missing)
		if k=="haneoka":
			for locale in ["en","ja","ko","zh_CN"]:
				host.set_value("language",locale)
				await frames(5)
				a.choose(a.db.places["C2-A"])
				await shot(locale)
			var lift_path=a.db.route(a.foot,a.db.places["W5-A"])
			var changes=0
			for j in range(1,lift_path.size()):
				if abs(lift_path[j].y-lift_path[j-1].y)>2:changes+=1
			print("W5-A path ",lift_path.size()," lift edges ",changes)
			a.goal=a.db.places["W5-A"]
			a.replan()
			print("LIFT HINT ",a.hint)
			a.goal={}
			a.route.clear()
			a.db.network=null
		var id={"haneoka":"C2-A","hanasakigawa":"M2-360","tsukinomori":"M204"}[k]
		a.choose(a.db.places[id])
		await shot(id)
		var start_ms=Time.get_ticks_msec()
		a.navigate()
		print("PLAN ",id," ",Time.get_ticks_msec()-start_ms," ms ",a.route.size()," ",a.remaining," ",a.hint)
		var points=[]
		for p in a.route:points.append([p.x,p.y,p.z])
		FileAccess.open("res://reports/atlas/"+k+".json",FileAccess.WRITE).store_string(JSON.stringify(points))
		if a.opened:a.toggle(false)
		await frames(20)
		if k=="haneoka":
			await shot("walking")
			var times=[]
			for i in 65:
				var t=Time.get_ticks_usec()
				await get_tree().process_frame
				times.append((Time.get_ticks_usec()-t)/1000.)
			times.sort()
			print("FRAME ms median/p95 ",times[32]," ",times[61])
			a.toggle(true)
			await shot("route")
			a.level=2
			a.center=Vector2(-60,-120)
			a.zoom=22.
			a.desired=22.
			await shot("upstairs")
			key(KEY_ESCAPE)
			print("CLOSE ",not a.opened)
			await frames(4)
			host.player.warp(Vector3(-76.19,3.96,-123.55),PI)
			await frames(35)
			print("DOOR ",a.foot," ",a.actual," ",a.hint)
			await shot("door")
			host.controls.touch=true
			get_window().min_size=Vector2i(360,360)
			get_window().size=Vector2i(450,800)
			await frames(15)
			await shot("touch")
			a.toggle(true)
			a.style=2
			a.choose(a.db.places[id])
			await shot("portrait")
			a.style=0
			a.toggle(false)
			get_window().size=Vector2i(1280,720)
			await frames(8)
	print("ATLAS DONE")
	get_tree().quit()
