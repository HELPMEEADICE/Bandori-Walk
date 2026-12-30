extends RefCounted
# Each edge crosses the common boundary of two convex cells, never a centre-to-centre shortcut.
var graph:=AStar3D.new()
var cells:Array
var portals:={}
var buckets:={}
var lifts:={}

func load_graph(d:Dictionary,places:Array):
	cells=d.c
	graph.reserve_space(cells.size())
	for i in cells.size():
		var c=cells[i]
		var p:=Vector3((c[0]+c[2])/2,c[4],(c[1]+c[3])/2)
		graph.add_point(i,p)
		var key:=Vector2i(floori(p.x/6),floori(p.z/6))
		if not buckets.has(key):buckets[key]=[]
		buckets[key].append(i)
	for e in d.e:
		var i:=int(e[0])
		var j:=int(e[1])
		graph.connect_points(i,j)
		portals[Vector2i(mini(i,j),maxi(i,j))]=Vector2(e[2],e[3])
	var previous:={}
	for place in places:
		if place.kind!="lift":continue
		var p:=Vector3(place.p[0],place.p[1],place.p[2])
		var id:=nearest(p)
		if id<0:continue
		var car:String=place.id.left(-1)
		if previous.has(car):
			var j:int=previous[car]
			graph.connect_points(j,id)
			lifts[Vector2i(j,id)]=Vector2(p.x,p.z)
			lifts[Vector2i(id,j)]=Vector2(p.x,p.z)
		previous[car]=id

func nearest(p:Vector3,tolerance:=.22)->int:
	var best:=-1
	var score:=tolerance*tolerance
	var key:=Vector2i(floori(p.x/6),floori(p.z/6))
	for x in range(-1,2):
		for y in range(-1,2):
			for id in buckets.get(key+Vector2i(x,y),[]):
				var c=cells[id]
				var q:=Vector3(clampf(p.x,c[0],c[2]),c[4],clampf(p.z,c[1],c[3]))
				var d:=p.distance_squared_to(q)
				if d<score:
					best=id
					score=d
	return best

func plan(start:Vector3,end:Vector3)->PackedVector3Array:
	var path:=PackedVector3Array()
	var first:=nearest(start)
	var last:=nearest(end)
	if first<0 or last<0:return path
	var ids:=graph.get_id_path(first,last)
	if ids.is_empty():return path
	path.append(start)
	for n in range(1,ids.size()):
		var i:=ids[n-1]
		var j:=ids[n]
		var a:float=cells[i][4]
		var b:float=cells[j][4]
		if lifts.has(Vector2i(i,j)):
			var lobby:Vector2=lifts[Vector2i(i,j)]
			path.append(Vector3(lobby.x,a,lobby.y))
			path.append(Vector3(lobby.x,b,lobby.y))
		else:
			var p:Vector2=portals[Vector2i(mini(i,j),maxi(i,j))]
			path.append(Vector3(p.x,(a+b)/2,p.y))
	path.append(end)
	return path
