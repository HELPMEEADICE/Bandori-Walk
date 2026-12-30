extends "res://tools/validation/seats018.gd"
func start(game:Node)->void:
	host=game
	a=host.player
	await host.manager.finished
	await get_tree().physics_frame
	var c:Node=host.manager.current
	var sys:Node=c.seats
	var list:Array=sys.by_source["Court.Shade.BattenSeat~002"]
	var s:Dictionary=list[1]
	for other in [list[0],list[2]]:
		var pos=entry(sys,other)
		print("TEST ",pos," ",other.p," ",sys.via," ",sys.stand," ",sys.lateral," ",sys.scoot)
		if pos!=null:print("ACCESS ",sys.plan(s,pos))
		for j in 9:
			var p:Vector3=s.p-Vector3.UP*s.height+(other.p-s.p)*(j/8.)
			print("PROBE ",j," ",sys._free(p+Vector3.UP*(s.height+.03),.155,.81,s.source)," ",sys._free(p+s.f*.219,.07,.40,s.source)," ",sys._free(p+s.f*.176,.075,.40,s.source))
	get_tree().quit()
