extends "res://tools/validation/weather.gd"
const ROOT:="res://reports/render014/layers/"
var errors:=[]
var shots:=[]
func take(label:String,n:=34) -> void:
	env.refresh_scene()
	await frames(n)
	var image=get_window().get_texture().get_image()
	if image.save_png(ROOT+label+".png")!=OK:errors.append(label)
	shots.append([label,host.settings.hour,env.weather.daylight,env._probe!=null and env._probe.visible,env.environment.sdfgi_enabled])
	print("LAYER ",shots.back())

func start(game):
	host=game
	env=host.atmosphere
	actor=host.player
	host.set_value("audio_bgm",0)
	await host.manager.finished
	host.overlay.visible=false
	slug="hanasakigawa"
	host.set_value("motion_preset",3)
	host.set_value("month",7)
	host.set_value("hour",16.)
	host.set_value("auto_exposure",false)
	env.apply_weather(0,true)
	host.set_value("freeze_weather",true)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(ROOT))
	actor.view_pitch.rotation.x=.18
	if "--probe" in args:
		host.set_value("reflection_probe",true)
		await take("probe",64)
		host.set_value("reflection_probe",false)
		await frames(4)
		if is_instance_valid(env._probe):env._probe.queue_free()
		env._probe=null
		await frames(20)
		get_tree().quit()
		return
	await take("gate")
	if "--wet" in args:
		for id in host.manager.SCHOOLS:
			if host.travel.school!=id:
				host.manager.request(id)
				await host.manager.finished
			host.overlay.visible=false
			actor.view_pitch.rotation.x=-.31
			host.set_value("hour",16.7)
			env.apply_weather(6,true)
			await take(id.to_lower()+"_film")
			host.set_value("puddles",.95)
			host.set_value("wetness",.94)
			env.force_update()
			await take(id.to_lower()+"_full")
		get_tree().quit()
		return
	for key in ["ibl","volume","grade","taa","motion_blur","ssr","shadows"]:
		host.set_value(key,false)
		await take("without_"+key)
		host.set_value(key,true)
	for i in 6:
		host.set_value("tonemap",i)
		await take("tone_"+str(i))
	classroom()
	await take("room",62)
	for key in ["ssil","ssao","contact","surface_detail","coat","refraction"]:
		var old=host.settings[key]
		host.set_value(key,false if old is bool else 0.)
		await take("room_without_"+key)
		host.set_value(key,old)
	host.set_value("sdfgi",true)
	await take("bounce",100)
	host.set_value("sdfgi",false)
	host.set_value("postprocess",false)
	await take("plain")
	host.set_value("postprocess",true)
	host.set_value("quality",1)
	host.set_value("render_scale",1.15)
	if get_window().scaling_3d_mode==Viewport.SCALING_3D_MODE_FSR2:errors.append("upscale")
	host.set_value("quality",2)
	host.set_value("dynamic_scale",true)
	host.set_value("target_fps",144)
	await frames(170)
	host.set_value("dynamic_scale",false)
	if absf(get_window().scaling_3d_scale-1.)>.001:errors.append("scale")
	var out:=FileAccess.open(ROOT+"logical.json",FileAccess.WRITE)
	out.store_string(JSON.stringify({"shots":shots,"errors":errors},"  "))
	out.close()
	print("LAYER_END ",errors)
	get_tree().quit(0 if errors.is_empty() else 1)
