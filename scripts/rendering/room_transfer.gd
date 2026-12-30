extends RefCounted
## Diffuse colour transfer inside covered spaces. The source assets use distinct
## fixture families for timber halls, plaster rooms, low-output music rooms and
## glazed galleries. Reuse these designations to interpolate *relative* skylight
## response. No sun position, direct illumination or light state is stored here.
##
## The volume covers the roof rectangle horizontally and -2.5 to +29.5 m vertically.
## It occupies 1.48 MB as RGBA8. No external texture or persistent bake is required.
const SIDE:=136
const PLANES:=20
const PITCH:=1.6
const MIN_Y:=-2.5
const PLANE:=SIDE*SIDE
const ZERO:=128./255.
const NEUTRAL:=Color(ZERO,ZERO,ZERO,ZERO)
var _weights:=PackedFloat32Array()
var _sums:=PackedColorArray()
var _touched:=PackedInt32Array()
var _corner:Vector2
var _step:Vector2

# r,g,b adjust local diffuse response. Alpha varies the residual sky fraction.
# Multipliers remain relative to the current time, indirect light and weather.
func _family(slug:String, fixture:Dictionary) -> Array:
	if fixture.outdoor:return []
	var label:String=fixture.id
	var wing:String=fixture.building
	if slug=="hanasakigawa":
		if wing=="Gym" and fixture.lofty:return [Color(.38,-.18,-.62,-.11),10.,11.]
		if wing=="Hall" and fixture.lofty:return [Color(.20,.08,-.07,.07),8.5,7.]
		if label.contains("Fluorescent"):return [Color(.27,.49,.55,.14),4.1,3.55]
		if label.contains(".Fill."):return [Color(.53,.38,.24,.11),6.3,3.5]
		if label.contains("Entrance"):return [Color(.07,.43,.48,.17),5.,3.5]
	elif slug=="haneoka":
		if wing=="Gym" and fixture.lofty:return [Color(1.64,.24,-.58,-.17),9.,12.]
		if wing=="Hall" and fixture.lofty:return [Color(-.24,-.34,-.46,-.13),9.2,10.]
		if wing=="Pool":return [Color(.46,.62,.54,.22),7.7,7.]
		if label.contains("Fluorescent"):return [Color(.98,1.04,.71,.28),4.4,3.52]
		if label.contains("Corridor"):return [Color(.16,.26,.15,.14),4.,3.52]
		if label.contains("Ambient"):return [Color(.25,.39,.36,.17),5.4,3.54]
	elif slug=="tsukinomori":
		# Low ceiling downlights over timber tables return warm light to the plaster.
		if wing=="D" and label.contains("Downlight"):return [Color(1.32,.52,-.26,.05),4.6,4.05]
		if label.contains("GenkanLight"):return [Color(1.88,1.56,1.16,.38),6.4,4.3]
		if label.contains("CagedLight"):
			if wing=="P":return [Color(-.35,.45,.84,.18),6.9,6.7]
			return [Color(.72,.57,.05,.12),8.7,8.1]
		if label.contains("Batten"):
			# Low-output warm music-room fittings accompany dark walnut and felt.
			if fixture.color.b<.8 and fixture.base*fixture.native_gain<9.:
				return [Color(-.61,-.69,-.69,-.53),4.1,4.3]
			return [Color(.64,.57,.53,.27),4.1,4.3]
		if label.contains("BoxLight"):return [Color(.35,.31,.32,.21),4.1,4.3]
		if wing=="H" and fixture.size>1.:return [Color(.37,.22,.15,.20),5.2,5.]
	return []

func _spread(at:Vector3, delta:Color, radius:float, height:float) -> void:
	var middle:=at.y-height*.46
	var scale:=height*.72
	var x0:=clampi(floori((at.x-radius-_corner.x)/_step.x),0,SIDE)
	var x1:=clampi(ceili((at.x+radius-_corner.x)/_step.x),0,SIDE)
	var y0:=clampi(floori((middle-scale-MIN_Y)/PITCH),0,PLANES)
	var y1:=clampi(ceili((middle+scale-MIN_Y)/PITCH),0,PLANES)
	var z0:=clampi(floori((at.z-radius-_corner.y)/_step.y),0,SIDE)
	var z1:=clampi(ceili((at.z+radius-_corner.y)/_step.y),0,SIDE)
	for y in range(y0,y1):
		var dy:=absf((MIN_Y+(float(y)+.5)*PITCH-middle)/scale)
		var taper:=1.-smoothstep(.58,1.,dy)
		if taper<.001:continue
		for z in range(z0,z1):
			var dz:=(_corner.y+(float(z)+.5)*_step.y-at.z)/radius
			var start:=y*PLANE+z*SIDE
			for x in range(x0,x1):
				var dx:=(_corner.x+(float(x)+.5)*_step.x-at.x)/radius
				var weight:=taper*(1.-smoothstep(.33,1.,dx*dx+dz*dz))
				if weight<=.001:continue
				var index:=start+x
				if _weights[index]==0.:_touched.append(index)
				_weights[index]+=weight
				_sums[index]+=delta*weight

func build(slug:String, lights:Array, rect) -> Texture3D:
	if not RenderingServer.get_rendering_device() or lights.is_empty() or rect[2]<=0. or rect[3]<=0.:return null
	_weights.resize(PLANE*PLANES)
	_sums.resize(PLANE*PLANES)
	_sums.fill(Color(0.,0.,0.,0.))
	_corner=Vector2(rect[0],rect[1])
	_step=Vector2(rect[2],rect[3])/float(SIDE)
	for light in lights:
		var term:=_family(slug,light)
		if not term.is_empty():_spread(light.pos,term[0],term[1],term[2])
	if _touched.is_empty():return null
	var layers:Array[Image]=[]
	for y in PLANES:
		var image:=Image.create(SIDE,SIDE,false,Image.FORMAT_RGBA8)
		image.fill(NEUTRAL)
		layers.append(image)
	for index in _touched:
		var y:=floori(float(index)/PLANE)
		var z:=floori(float(index%PLANE)/SIDE)
		var delta:Color=_sums[index]/maxf(.98,_weights[index])
		layers[y].set_pixel(index%SIDE,z,NEUTRAL+delta*.25)
	var lut:=ImageTexture3D.new()
	if lut.create(Image.FORMAT_RGBA8,SIDE,SIDE,PLANES,false,layers)!=OK:
		push_error("Failed to prepare indoor diffuse response")
		return null
	return lut

