extends "res://tools/validation/seat_perf.gd"

func start(game:Node)->void:
	host=game
	await host.manager.finished
	var c:Node=host.manager.current
	var motion:Node=c.motion
	var a:Node=host.player
	host.overlay.show_debug("interaction")
	for lang in ["en","ja","ko","zh_CN"]:
		host.set_value("language",lang)
		for j in 6:await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://reports/windows019/"+lang+".png")
		print(lang," ",host.overlay.tr("CMD_SUMMER_WINDOW")," ",host.overview().apertures)
	await host.perform("summer_window")
	for j in 100:await get_tree().physics_frame
	print("SHORTCUT ",a.position," ",motion.aimed().get("id","")," ",motion.groups["curtain/M2-360.Drape~003"].value)
	if not c.seats.begin(c.seats.by_source["Year2.M2-360.Chair~004"][0]):
		get_tree().quit(2)
		return
	for j in 245:await get_tree().physics_frame
	a.rotation.y=PI
	a.view_pitch.rotation.x=.1
	await sample("shut")
	motion.set_target("curtain/M2-360.Drape~003",1.)
	motion.set_target("window/M2-Hall.Sash~035",1.)
	await sample("open")
	host.set_value("weather",10)
	host.set_value("wind_direction",-90.)
	host.atmosphere.force_update()
	await sample("rain")
	print("STORM ",motion.air.supply," ",motion.air.flow," ",motion.air.wet," ",motion.air.active_id)
	motion.set_target("window/M2-Hall.Sash~035",0.)
	await sample("shut_storm")
	print("DRYING ",motion.air.supply," ",motion.air.flow," ",motion.air.wet," source ",motion.air.active_id," sash ",motion.groups["window/M2-Hall.Sash~035"].value)
	var file:=FileAccess.open("res://reports/windows019/frame_times.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(results,"  "))
	file.close()
	get_tree().quit()
