extends RefCounted
## Lighting and moving assemblies use the same immutable rest pose as the mesh bank.
const Geo=preload("res://scripts/world/geometry.gd")

static func _fold_pin(a:Dictionary,pitch:float) -> Transform3D:
	var side:=1. if a.anchor[0]>0 else -1.
	var parity:=1. if int(a.index)%2==0 else -1.
	var l:float=a.length
	var angle:float=(PI if side>0 else 0.0)-acos(clampf(pitch/l,-1.,1.))*parity*side
	var o:=Vector3(a.anchor[0]-side*a.index*pitch,a.anchor[2],-a.anchor[1]+parity*sqrt(maxf(l*l-pitch*pitch,0.))*.5)
	return Transform3D(Basis(Vector3.UP,angle),o)

static func fold(a:Dictionary,q:float) -> Transform3D:
	var p:float=a.pitch
	var w:=lerpf(a.closed_pitch,p,q)
	if a.get("carrier","")!="":
		var side:=1. if a.anchor[0]>0 else -1.
		var parity:=1. if int(a.index)%2==0 else -1.
		var l:float=a.length
		var dx:float=(p-w)*side*a.index
		var dz:float=parity*(sqrt(l*l-w*w)-sqrt(l*l-p*p))*.5
		var roll:float=dx/float(a.radius) if a.carrier=="wheel" else 0.
		return Transform3D(Basis(Vector3.FORWARD,roll),Vector3(dx,0,dz))
	return _fold_pin(a,p).affine_inverse()*_fold_pin(a,w)

static func transform(p:Dictionary,q:float) -> Transform3D:
	var t:Transform3D=p.origin
	var s:Dictionary=p.spec
	if s.mode=="light":return t
	if s.mode=="fold":return t*fold(s,q)
	var d:=lerpf(s.closed,s.open,q)
	var axis:Vector3=p.axis
	match s.mode:
		"slide": t.origin+=t.basis*axis*d
		"swing": t.basis=t.basis*Basis(axis,deg_to_rad(d))
		"retract":
			var pivot:=axis*float(s.anchor)
			var scaled:=Basis.from_scale(Vector3.ONE+axis.abs()*(d/float(s.span)))
			t=t*Transform3D(scaled,pivot-scaled*pivot)
	return t

static func touches(transform_:Transform3D,size_:Vector3,feet:Vector3,height:float,radius:float) -> bool:
	# Closest segment point for standing/crouched capsules. Iterate to handle tilted panels.
	var inv:=transform_.basis.transposed()
	var low:=feet.y+radius
	var high:=feet.y+height-radius
	var a:=Vector3(feet.x,clampf(transform_.origin.y,low,high),feet.z)
	var p:=inv*(a-transform_.origin)
	var half:=size_*.5
	var closest:=p.clamp(-half,half)
	for i in 3:
		a.y=clampf((transform_*closest).y,low,high)
		p=inv*(a-transform_.origin)
		closest=p.clamp(-half,half)
	return p.distance_squared_to(closest)<(radius+.014)*(radius+.014)

