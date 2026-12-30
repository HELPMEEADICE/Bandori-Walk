extends RefCounted
const IO=preload("res://scripts/core/platform_io.gd")
const ORDER=["green","path","sport","tree","slab","room","step","wall","glass","door"]
var levels:Array
var bounds:Rect2
var shapes:=[]
var bins:={}
var places:={}
var school:String
var network
var zone:={}
var priorities:=[]
const SPECIAL=["astro","class_1a","music","council","stage","practice","field","gym","gate","hall","pool","library","cafeteria","roof","dining","audience"]
func read_asset(file:String):
	var buf:=IO.read_asset("res://assets/schools/"+school+"/"+file+".bw")
	return JSON.parse_string(buf.decompress_dynamic(16777216,FileAccess.COMPRESSION_DEFLATE).get_string_from_utf8())

func _init(key:String):
	school=key
	var raw=read_asset("atlas")
	levels=raw.levels
	var ext=raw.bounds
	bounds=Rect2(ext[0],ext[1],ext[2]-ext[0],ext[3]-ext[1])
	for p in raw.places:
		p.f=int(p.f)
		p.pos=Vector3(p.p[0],p.p[1],p.p[2])
		p.xy=Vector2(p.p[0],p.p[2])
		p.priority=16 if p.kind=="building" else SPECIAL.find(p.kind)
		if p.priority<0:p.priority=30 if p.kind in ["lift","stairs","stair","class","classroom"] else 40
		places[p.id]=p
		priorities.append(p)
	priorities.sort_custom(func(a,b):return a.priority<b.priority)
	for row in raw.shapes:
		var poly:=PackedVector2Array()
		for i in range(0,row[2].size(),2):poly.append(Vector2(row[2][i],row[2][i+1]))
		var box:=Rect2(poly[0],Vector2.ZERO)
		for v in poly:box=box.expand(v)
		var id:=shapes.size()
		var kind:int=ORDER.find(row[1])
		if row[1] in ["court","sportline"]:kind=2
		if kind!=3 and Geometry2D.triangulate_polygon(poly).is_empty():continue
		shapes.append([int(row[0]),kind,poly,row[3],box.grow(.1),row[1]])
		for x in range(floori(box.position.x/20),floori(box.end.x/20)+1):
			for y in range(floori(box.position.y/20),floori(box.end.y/20)+1):
				var key2:=Vector2i(x,y)
				if not bins.has(key2):bins[key2]=[]
				bins[key2].append(id)

func query(rect:Rect2,level:int,detail:int)->Array:
	var result:=[[],[],[],[],[],[],[],[],[],[]]
	var seen:={}
	for x in range(floori(rect.position.x/20),floori(rect.end.x/20)+1):
		for y in range(floori(rect.position.y/20),floori(rect.end.y/20)+1):
			for i in bins.get(Vector2i(x,y),[]):
				if seen.has(i):continue
				seen[i]=true
				var s=shapes[i]
				if s[1]<=detail and s[0] in [0,level] and rect.intersects(s[4]):result[s[1]].append(s)
	return result

func at(p:Vector2,f:int)->Array:
	var hit:=[]
	for i in bins.get(Vector2i(floori(p.x/20),floori(p.y/20)),[]):
		var s=shapes[i]
		if s[0]==f and s[1] in [4,5] and s[4].has_point(p) and Geometry2D.is_point_in_polygon(p,s[2]):
			if s[1]==5:return s
			hit=s
	return hit

func layer(y:float,prev:=0)->int:
	if prev>0 and absf(levels[prev-1]-y)<(2.38 if school=="tsukinomori" else 2.03):return prev
	var best:=1
	for i in levels.size():
		if absf(y-levels[i])<absf(y-levels[best-1]):best=i+1
	return best

func route(start:Vector3,p:Dictionary):
	if not network:
		network=preload("res://scripts/atlas/network.gd").new()
		network.load_graph(read_asset("walk"),places.values())
	for d in p.get("doors",[]):
		var path:PackedVector3Array=network.plan(start,Vector3(d[0],d[1],d[2]))
		if not path.is_empty():return path
	if p.has("landing"):
		var d=p.landing
		return network.plan(start,Vector3(d[0],d[1],d[2]))
	return network.plan(start,p.pos)
