extends Node
## Two steady decks plus short-lived tails when the user changes tracks rapidly.
const DIR="res://assets/audio/music/"
const FADE=5.0
var tracks:Array
var streams:Array[AudioStreamWAV]=[]
var decks:Array=[]
var current:=-1
var mode:=-1
var settings:Dictionary
var duck:=0.
var rng:=RandomNumberGenerator.new()

func setup(cfg:Dictionary):
	settings=cfg
	if OS.has_feature("web"):return
	rng.randomize()
	tracks=JSON.parse_string(FileAccess.get_file_as_string(DIR+"tracks.json"))
	for t in tracks:
		var stream=AudioStreamWAV.load_from_buffer(FileAccess.get_file_as_bytes(DIR+t.file.get_basename()+".bw"))
		stream.loop_begin=int(t.loop_start)
		stream.loop_end=int(t.loop_end)
		# The mixer wraps on the sample boundary even if the main thread is loading a school.
		stream.loop_mode=AudioStreamWAV.LOOP_FORWARD
		streams.append(stream)
	change("audio_mode")

func change(key:String):
	if OS.has_feature("web"):return
	mode=settings.audio_mode
	if mode==4:
		_switch(-1)
	elif key=="audio_track" or mode in [2,3]:
		_switch(int(settings.audio_track))
	elif current<0:
		_switch(rng.randi_range(0,3) if mode==0 else 0)

func _switch(index:int):
	if index==current:return
	for d in decks:
		d.start=d.gain
		d.active=false
		d.elapsed=0.
		d.duration=FADE if decks.size()<3 else .18
	current=index
	if index<0:return
	var voice=AudioStreamPlayer.new()
	voice.bus="BGM"
	voice.stream=streams[index]
	voice.volume_db=-80.
	add_child(voice)
	voice.play()
	decks.append({"player":voice,"index":index,"active":true,"gain":0.,"start":0.,"elapsed":0.,"duration":FADE if decks.size() else .85})

func _process(dt:float):
	duck=move_toward(duck,0.,dt*1.7)
	for d in decks.duplicate():
		d.elapsed+=dt
		var phase:=clampf(d.elapsed/d.duration,0.,1.)
		d.gain=sin(phase*PI*.5) if d.active else d.start*cos(phase*PI*.5)
		var p:AudioStreamPlayer=d.player
		p.volume_db=maxf(-80.,linear_to_db(d.gain)-19.2-float(tracks[d.index].lufs)-duck)
		if not d.active:
			if phase>=1.:
				p.stop()
				p.queue_free()
				decks.erase(d)
		elif mode!=2 and phase>=1. and p.get_playback_position()>=streams[current].get_length()-FADE:
			_switch((current+(rng.randi_range(1,3) if mode==0 else 1))%streams.size())
