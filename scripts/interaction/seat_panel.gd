extends RefCounted
## Hanasakigawa HallSeatBlock dimensions are in generation/hall.py, seat_block().
## Keep the original draw immutable and substitute only this row during use.
const Geo=preload("../world/geometry.gd")
const PIVOT=Vector3(0,.376,.047)
var root:Node3D
var panel:MeshInstance3D
var handle:Array
var old_visible:=true

func inside(p:Vector3,x:float)->bool:
	if absf(p.x-x)>.236:return false
	var inv:=Basis(Vector3.RIGHT,deg_to_rad(-21.))
	var oak:=abs(inv*(p-Vector3(x,.536,.043))) as Vector3
	var cloth:=abs(inv*(p-Vector3(x,.558,.091))) as Vector3
	return (oak.y<.207 and oak.z<.038) or (cloth.y<.206 and cloth.z<.0535)

func open(parent:Node3D,s:Dictionary)->bool:
	if not s.has("draw") or not is_instance_valid(s.draw[0]):return false
	handle=s.draw
	var node:Node3D=handle[0]
	var source:Mesh=node.mesh if handle[1]<0 else node.multimesh.mesh
	var base:=ArrayMesh.new()
	var pad:=ArrayMesh.new()
	var triangles:=0
	for i in source.get_surface_count():
		var arr:=source.surface_get_arrays(i)
		var vertices:PackedVector3Array=arr[Mesh.ARRAY_VERTEX]
		var indices:PackedInt32Array=arr[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			indices.resize(vertices.size())
			for j in indices.size():indices[j]=j
		var moving:=PackedInt32Array()
		var fixed:=PackedInt32Array()
		var selected:=PackedByteArray()
		selected.resize(vertices.size())
		for j in vertices.size():selected[j]=int(inside(vertices[j],s.panel))
		for j in range(0,indices.size(),3):
			var split:=selected[indices[j]] and selected[indices[j+1]] and selected[indices[j+2]]
			var dest:=moving if split else fixed
			for k in 3:dest.append(indices[j+k])
		triangles+=moving.size()/3
		var mat:Material=node.get_active_material(i) if handle[1]<0 else source.surface_get_material(i)
		for mesh in [base,pad]:
			var subset:=fixed if mesh==base else moving
			if subset.is_empty():continue
			arr[Mesh.ARRAY_INDEX]=subset
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr)
			mesh.surface_set_material(mesh.get_surface_count()-1,mat)
	if triangles!=88:
		push_warning("Seat panel triangle mismatch "+s.id+" "+str(triangles))
		return false
	root=Node3D.new()
	parent.add_child(root)
	root.transform=handle[2]
	var row:=MeshInstance3D.new()
	row.mesh=base
	root.add_child(row)
	panel=MeshInstance3D.new()
	panel.mesh=pad
	root.add_child(panel)
	if handle[1]<0:
		old_visible=node.visible
		node.visible=false
	else:Geo.instance_pose(handle,handle[2].translated(Vector3.DOWN*400.))
	return true

func set_open(value:float)->void:
	var turn:=Basis(Vector3.RIGHT,deg_to_rad(69.)*value)
	panel.transform=Transform3D(turn,PIVOT-turn*PIVOT)

func close()->void:
	if is_instance_valid(handle[0]):
		if handle[1]<0:handle[0].visible=old_visible
		else:Geo.instance_pose(handle,handle[2])
	root.queue_free()
