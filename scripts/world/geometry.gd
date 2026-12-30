extends RefCounted
## Campus data uses row-major 3×4 affine matrices in Godot metres.

static func v(a: Array) -> Vector3:
	return Vector3(a[0],a[1],a[2])

static func xf(a: Array) -> Transform3D:
	return Transform3D(
		Vector3(a[0],a[4],a[8]),
		Vector3(a[1],a[5],a[9]),
		Vector3(a[2],a[6],a[10]),
		Vector3(a[3],a[7],a[11]))

static func local_box(xf_: Transform3D, size_: Vector3, pt: Vector3) -> float:
	var d := abs(xf_.basis.transposed()*(pt-xf_.origin)) as Vector3
	return (d-size_*.5).max(Vector3.ZERO).length_squared()

static func room_area(matrix: Transform3D, size_: Vector3) -> AABB:
	return matrix * AABB(size_*-.5,size_)

static func instance_pose(handle: Array, xform: Transform3D) -> void:
	if int(handle[1])<0:
		handle[0].transform=xform
	else:
		handle[0].multimesh.set_instance_transform(int(handle[1]),xform)

