extends Node3D
const Score=preload("res://scripts/audio/score.gd")
const Surface=preload("res://scripts/audio/surface.gd")
const Field=preload("res://scripts/audio/field.gd")
const ROUTES={"Room":"Master","BGM":"Master","UI":"Master","Ambience":"Room","Weather":"Room","Footsteps":"Room","Interaction":"Room","Outside":"Ambience","BehindWall":"Interaction"}
const CHANNELS=["Master","BGM","Ambience","Weather","Footsteps","Interaction","UI"]
const MASK=1|8|16|64
var host:Node
var player:CharacterBody3D
var campus:Node3D
var surface:Surface
var score=Score.new()
var field=Field.new()
var reverb=AudioEffectReverb.new()
var filters=[]
var cache={}
var previous={}
var rng=RandomNumberGenerator.new()
var stats={}
var mechanisms={}
var markers:Label
var sources:Node3D
var _ui:AudioStreamPlayer
var last_step:=""
var events:Array=[]
var fetching:Dictionary={}

func stream_sample(id:String,voice:Node,loop:bool)->void:
	var key:="field/"+id
	if not cache.has(key):
		var ok:bool=await preload("res://scripts/core/web_asset_manager.gd").fetch(get_tree(),key,4)
		if not ok:
			fetching[id]=Time.get_ticks_msec()+5000
			if not loop and is_instance_valid(voice):voice.queue_free()
			return
		if not cache.has(key):
			sample(id,"field",loop)
			preload("res://scripts/core/web_asset_manager.gd").host().drop(key)
	fetching.erase(id)
	if is_instance_valid(voice):
		voice.stream=cache[key]
		if not loop:voice.play()

func setup(game):
	host=game
	player=game.player
	rng.randomize()
	for bus in ROUTES:
		if AudioServer.get_bus_index(bus)<0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count-1,bus)
		AudioServer.set_bus_send(AudioServer.get_bus_index(bus),ROUTES[bus])
	reverb.wet=0.
	reverb.dry=1.
	_effect("Room",reverb)
	for bus in ["Outside","Weather","BehindWall"]:
		var fx=AudioEffectLowPassFilter.new()
		fx.cutoff_hz=1300. if bus=="BehindWall" else 19500.
		fx.resonance=.707
		_effect(bus,fx)
		if bus!="BehindWall":filters.append(fx)
	var limiter=AudioEffectHardLimiter.new()
	limiter.ceiling_db=-2.3
	limiter.release=.18
	_effect("Master",limiter)
	_volumes(1.)
	_ui=AudioStreamPlayer.new()
	add_child(_ui)
	_ui.bus="UI"
	_ui.volume_db=-13.
	_ui.stream=sample("button")
	add_child(score)
	score.setup(host.settings)
	add_child(field)
	field.setup(self)
	player.contact_sound.connect(foot)
	markers=Label.new()
	markers.position=Vector2(24,104)
	markers.add_theme_color_override("font_outline_color",Color.BLACK)
	markers.add_theme_constant_override("outline_size",5)
	var canvas=CanvasLayer.new()
	add_child(canvas)
	canvas.add_child(markers)

func _effect(bus,fx):
	var i=AudioServer.get_bus_index(bus)
	for j in AudioServer.get_bus_effect_count(i):
		if AudioServer.get_bus_effect(i,j).get_class()==fx.get_class():
			AudioServer.remove_bus_effect(i,j)
			break
	AudioServer.add_bus_effect(i,fx)

func _volumes(weight:float):
	for bus in CHANNELS:
		var index=AudioServer.get_bus_index(bus)
		# Master fader follows bus effects. Apply its gain to the inputs so the
		# hard limiter stays last even when the user raises every fader.
		if bus=="Master":continue
		var value=float(host.settings["audio_"+bus.to_lower()])/80.*float(host.settings.audio_master)/80.
		value*=1.04 if bus=="BGM" else 1.117
		var gain=lerpf(AudioServer.get_bus_volume_linear(index),value*value,weight)
		AudioServer.set_bus_volume_linear(index,0. if gain<.0001 else gain)

func _process(delta):
	_volumes(1.-exp(-delta*18.))
	var room=AudioServer.get_bus_index("Room")
	var volume=lerpf(AudioServer.get_bus_volume_linear(room),0. if host.manager.loading else 1.,1.-exp(-delta*20.))
	AudioServer.set_bus_volume_linear(room,volume)
	markers.visible=host.settings.audio_debug and is_instance_valid(campus)
	if markers.visible:
		markers.text="%s   ·   %s   ·   %.0f Hz   ·   %d%%"%[tr("SND_"+field.zone.to_upper()),tr("SND_"+field.ground.to_upper()),filters[0].cutoff_hz,field.opening*100.]
		for s in sources.get_children():
			if s is AudioStreamPlayer3D:
				var tag=s.get_node("Tag")
				tag.visible=s.playing and s.volume_db>-56
				if tag.visible:tag.text=tr("SND_"+str(tag.get_meta("clip")).to_upper())
	elif is_instance_valid(sources):
		for s in sources.get_children():
			if s is AudioStreamPlayer3D:s.get_node("Tag").visible=false

func sample(id:String,group:String="foley",loop:bool=false)->AudioStreamWAV:
	var key=group+"/"+id
	if not cache.has(key):
		var sound=AudioStreamWAV.load_from_buffer(FileAccess.get_file_as_bytes("res://assets/audio/"+key+".bw"))
		if loop:
			sound.loop_end=roundi(sound.get_length()*sound.mix_rate)
			sound.loop_mode=AudioStreamWAV.LOOP_FORWARD
		cache[key]=sound
	return cache[key]

func mount(c):
	campus=c
	surface=Surface.new()
	surface.setup(c)
	surface.manager=host.atmosphere.weather
	host.atmosphere.rain.canopy(surface.trees)
	sources=Node3D.new()
	add_child(sources)
	c.motion.sound.connect(device)
	if is_instance_valid(c.lifts):c.lifts.pressed.connect(func(pos):shot("button",pos,-3.))
	field.mount()

func unmount():
	field.reset()
	mechanisms.clear()
	if is_instance_valid(sources):sources.queue_free()
	campus=null
	surface=null

func cast(a:Vector3,b:Vector3,mask:int=MASK)->Dictionary:
	var query=PhysicsRayQueryParameters3D.create(a,b,mask)
	return get_world_3d().direct_space_state.intersect_ray(query)

func spatial(id:String,bus:String,pos:Vector3,reach:float=24.)->AudioStreamPlayer3D:
	var s=AudioStreamPlayer3D.new()
	s.bus=bus
	s.unit_size=1.85
	s.max_distance=reach
	s.max_db=1.
	s.position=pos
	s.volume_db=-80.
	sources.add_child(s)
	var tag=Label3D.new()
	tag.name="Tag"
	tag.set_meta("clip",id.rstrip("01234"))
	tag.font_size=28
	tag.outline_size=8
	tag.modulate=Color("8efada")
	tag.no_depth_test=true
	tag.billboard=BaseMaterial3D.BILLBOARD_ENABLED
	tag.visible=false
	tag.position.y=.17
	s.add_child(tag)
	return s

func count(id):
	stats[id]=stats.get(id,0)+1
	if host.testing and events.size()<2500:events.append([Time.get_ticks_msec(),id,field.zone])

func shot(id:String,pos:Vector3,db:float=0.,bus:String="Interaction",pitch:float=1.)->AudioStreamPlayer3D:
	if not is_instance_valid(campus) or pos.distance_squared_to(field.eye)>540:return null
	var s=spatial(id,bus,pos)
	s.stream=sample(id)
	s.volume_db=db+rng.randf_range(-.85,.85)+linear_to_db(clampf(pos.distance_to(field.eye)/s.unit_size,.08,1.))
	s.pitch_scale=pitch*rng.randf_range(.968,1.032)
	if bus=="Interaction":
		var wall=cast(field.eye,pos.move_toward(field.eye,.22))
		if not wall.is_empty() and wall.position.distance_to(pos)>.42:
			s.bus="BehindWall"
			s.volume_db-=9.
		score.duck=maxf(score.duck,.8)
	s.finished.connect(s.queue_free)
	s.play()
	count(id)
	return s

func thunder(distance:float)->void:
	if not is_instance_valid(campus):return
	var s:=AudioStreamPlayer.new()
	s.bus="Weather"
	if not OS.has_feature("web"):s.stream=sample("thunder","field")
	s.pitch_scale=rng.randf_range(.84,1.04)
	s.volume_linear=clampf(680./distance,.19,.84)
	sources.add_child(s)
	s.finished.connect(s.queue_free)
	if OS.has_feature("web"):stream_sample("thunder",s,false)
	else:s.play()
	count("thunder")

func variant(mat:String)->String:
	var pick=rng.randi_range(0,4)
	if previous.get(mat)==pick:pick=(pick+1+rng.randi_range(0,3))%5
	previous[mat]=pick
	return mat+str(pick)

func foot(kind:String,side:float,run:float,duck:float,grade:float,impact:float):
	if not is_instance_valid(campus) or not player.active or host.photo.enabled:return
	var p:Vector3=player.position+player.basis.x*.105*side
	var hit=cast(p+Vector3.UP*.29,p-Vector3.UP*.5)
	if hit.is_empty() or hit.collider is AnimatableBody3D:return
	p=hit.position
	var mat=surface.finish(p,campus.collision_info(hit))
	var wet=surface.water(p,host.atmosphere.weather.current,mat,hit.normal.y)
	var gain=-2.5+run*3.2-duck*8.
	var rate=1.+run*.075-duck*.055
	if kind=="jump":
		gain-=4.
		shot("jump",p,-7.,"Footsteps")
	elif kind=="land":
		gain=clampf(impact-5.,-3.,1.)
		shot("land",p,gain-5.,"Footsteps")
		rate=.9
	elif player.view.gait_stairs>.22:
		kind="up" if grade>0. else "down"
		rate+=.05 if grade>0. else -.065
		gain+=-.6 if grade>0. else 1.4
	if wet=="puddle":host.atmosphere.footprint(p)
	last_step=mat+" "+wet+" "+kind
	count(kind)
	shot(variant(mat),p,gain-(3. if wet=="puddle" else 0.),"Footsteps",rate)
	if wet!="":shot(variant(wet),p,gain-(5. if wet=="wet" else 1.),"Footsteps",rate)
	if run>.4 or kind in ["jump","land"] or rng.randf()<.17:shot("cloth",p+Vector3.UP*.94,gain-18.,"Footsteps")

func device(key:String,g:Dictionary,end:bool):
	if not is_instance_valid(campus):return
	var part:Dictionary=g.parts[0]
	var pos:Vector3=part.pose*part.local[0][0].origin if part.local.size() else part.pose.origin
	if g.kind=="light":pos=g.get("contact",pos)
	if mechanisms.has(key):
		for old in mechanisms[key]:
			if is_instance_valid(old):
				var fade=old.create_tween()
				fade.tween_property(old,"volume_db",-65.,.05)
				fade.tween_callback(old.queue_free)
		mechanisms.erase(key)
	if end:
		if g.kind in ["door","gate","cubicle","window"] and (g.value<.01 or g.blocked):shot("lock",pos,-4.)
		return
	var id="slide"
	match g.kind:
		"light":id="switch"
		"window":
			id="window_open" if g.target>g.value else "window_close"
			if g.value<.01:shot("handle",pos,-9.)
			if part.spec.mode=="slide":shot("slide",pos,-12.)
		"gate","curtain":id=g.kind
		"door","cubicle":
			id=surface.doors.get(key,"wood_door")
			if g.target>g.value:shot("handle",pos,-5.)
	var playing=[]
	if g.kind=="door" and part.spec.mode=="slide":
		playing.append(shot("slide",pos,-3.))
		playing.append(shot(id,pos,-8.))
	else:playing.append(shot(id,pos,-3.))
	if g.kind!="light":mechanisms[key]=playing
