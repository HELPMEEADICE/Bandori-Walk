extends RefCounted
## Rough planar highlights from actual rectangular ceiling fixtures. Keep only
## lights whose downward axis intersects the original floor slab in the same room.
## Each reference borrows lamp_bank's dimmer so switches and weather stay in sync.
const Geo=preload("res://scripts/world/geometry.gd")
const COUNT:=12
const GLAZED:=["Checker","Gallery","Parquet","VarnishedCourt","DojoBoards","GymFloor",
	"Hall / Mint linoleum","Lino","Terrazzo","AquaFloor","Genkan","ClubTile","ShopLino"]
var image:ImageTexture
var _data:Image
var _records:Array[Dictionary]=[]
var _timer:=0.
var _empty:=true

func clear() -> void:
	_records.clear()
	image=null
	_data=null
	_empty=true
	_timer=0.

func prepare(campus:Dictionary, lamps) -> void:
	clear()
	if RenderingServer.get_rendering_device()==null:return
	var slabs:Dictionary={}
	for row in campus["static"]:
		if row[2]!="floor":continue
		var size:=Geo.v(row[1])
		if minf(size.x,size.z)<.65:continue
		var pose:=Geo.xf(row[0])
		# Ignore tilted floors and diagonal strips instead of extending a bounding
		# box through an adjacent wall.
		if absf(pose.basis.y.y)<.999 or maxf(absf(pose.basis.x.x),absf(pose.basis.x.z))<.999:continue
		var key:Array=campus.rooms[int(row[3])]
		var label:=str(key[0])+"/"+str(key[2])
		if not slabs.has(label):slabs[label]=[]
		slabs[label].append(Geo.room_area(pose,size))
	for src in lamps._fixtures:
		if src.outdoor or not src.is_area or src.axis.y>-.98 or src.size<.4 or src.size>2.65:continue
		var p:Vector3=src.pos
		var label:=str(src.building)+"/"+str(src.room)
		for slab:AABB in slabs.get(label,[]):
			var h:=p.y-slab.end.y
			if h<2.05 or h>4.6:continue
			if p.x<slab.position.x or p.x>slab.end.x or p.z<slab.position.z or p.z>slab.end.z:continue
			_records.append({"light":src,"floor":slab.end.y,
				"box":Color(slab.position.x,slab.position.z,slab.end.x,slab.end.z)})
			break
	if _records.is_empty():return
	_data=Image.create(COUNT,3,false,Image.FORMAT_RGBAF)
	_data.fill(Color(0.,0.,0.,0.))
	image=ImageTexture.create_from_image(_data)

func update(pos:Vector3,delta:float,force:bool) -> void:
	if image==null:return
	_timer-=delta
	if not force and _timer>0.:return
	_timer=.12
	var visible:Array=[]
	for item in _records:
		var lamp:Dictionary=item.light
		if lamp.gain<.002 or pos.y<item.floor-.25 or pos.y>lamp.pos.y+.2:continue
		var bounds:Color=item.box
		var dx:=pos.x-clampf(pos.x,bounds.r,bounds.b)
		var dz:=pos.z-clampf(pos.z,bounds.g,bounds.a)
		# Prioritize the current room, retaining a short blend through a doorway.
		var d2:=pos.distance_squared_to(lamp.pos)+144.*(dx*dx+dz*dz)
		if d2>=32.*32.:continue
		visible.append([d2,item])
	if visible.is_empty() and _empty:return
	_empty=visible.is_empty()
	visible.sort_custom(func(a,b):return a[0]<b[0])
	var cutoff:=sqrt(float(visible[COUNT][0])) if visible.size()>COUNT else 32.
	_data.fill(Color(0.,0.,0.,0.))
	for i in mini(COUNT,visible.size()):
		var item:Dictionary=visible[i][1]
		var src:Dictionary=item.light
		var p:Vector3=src.pos
		var fade:=1.-smoothstep(.70*cutoff,cutoff,sqrt(float(visible[i][0])))
		var energy:=minf(1.45,float(src.base)*float(src.gain)/44.)*fade
		var color:Color=src.color.srgb_to_linear()*energy
		_data.set_pixel(i,0,Color(p.x,p.y,p.z,src.size))
		_data.set_pixel(i,1,Color(color.r,color.g,color.b,item.floor))
		_data.set_pixel(i,2,item.box)
	image.update(_data)
