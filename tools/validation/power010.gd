extends SceneTree
# Isolated logic test. No visual claims.
const Pref=preload("res://scripts/core/preferences.gd")
const Atmosphere=preload("res://scripts/rendering/atmosphere.gd")
const Manager=preload("res://scripts/rendering/lamp_bank.gd")
const FILE:="res://.work/power010.cfg"

func _initialize()->void:
	var defaults:=Atmosphere.defaults()
	var a:=Pref.new()
	a.setup(defaults,true,FILE)
	a.nodisk=false
	a.flicker=false
	var bank:=Manager.new()
	bank._storage=a.lighting
	var count:=0
	for school in ["hanasakigawa","haneoka","tsukinomori"]:
		var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/schools/"+school+"/electric010.bw"))
		var mats:Array[Dictionary]=[]
		bank.set_campus(school,data.lights,mats)
		for key in bank.channels:
			bank._storage[school].group[key]=1+count%2
			count+=1
	a.mark()
	a.flush()
	var b:=Pref.new()
	b.setup(defaults,false,FILE)
	var ok:=not b.flicker and a.lighting==b.lighting
	print("CONFIG ROUNDTRIP ",count," channels, flicker disabled, equality ",ok)
	bank.free()
	quit(0 if ok else 1)
