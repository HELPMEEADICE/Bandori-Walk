extends RefCounted
## Optical data from optics.py. The input transform has converted world axes
## and the original camera-local basis. No rotations around local X are needed.


static func install(camera: Camera3D, source_pose: Transform3D, optics: Dictionary) -> void:
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.h_offset = 0.
	camera.v_offset = 0.
	camera.frustum_offset = Vector2.ZERO
	var shift := Vector2(optics.offset[0], optics.offset[1])
	camera.global_transform = source_pose
	match optics.type:
		"perspective":
			camera.set_perspective(optics.fov, optics.near, optics.far)
		"frustum":
			camera.set_frustum(optics.size, shift, optics.near, optics.far)
		"orthogonal":
			camera.set_orthogonal(optics.size, optics.near, optics.far)
			# Parallel lines permit an equivalent translation in the sensor plane.
			camera.global_position += source_pose.basis.x * shift.x + source_pose.basis.y * shift.y
		_:
			push_error("Unsupported projection " + str(optics.type))
	camera.reset_physics_interpolation()
