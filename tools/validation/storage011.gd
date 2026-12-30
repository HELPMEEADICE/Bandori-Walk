extends SceneTree
const Preferences=preload("res://scripts/core/preferences.gd")
const Atmosphere=preload("res://scripts/rendering/atmosphere.gd")
const Config:="user://touch-test-011.cfg"
func _initialize():
	var p:=Preferences.new()
	p.setup(Atmosphere.defaults(),false,Config)
	p.values.touch_layout={"falsefalsejump":Vector2(.875,.625)}
	p.values.touch_left=true
	p.values.stick_curve=1.5
	p.values.mobile_profile=4
	p.values.fps_limit=120
	p.mark()
	p.flush()
	var q:=Preferences.new()
	q.setup(Atmosphere.defaults(),false,Config)
	var ok:=true
	for field in ["touch_layout","touch_left","stick_curve","mobile_profile","fps_limit"]:
		print(field," ",q.values[field])
		ok=ok and q.values[field]==p.values[field]
	for i in 3:q.apply_keys()
	var actions:=InputMap.action_get_events("interact")
	ok=ok and actions.size()==2 and actions[0] is InputEventKey and actions[1] is InputEventJoypadButton
	print("storage and action bindings ",ok)
	quit(0 if ok else 1)
