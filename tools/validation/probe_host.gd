extends Node
var actor:=CharacterBody3D.new()
var cam:=Camera3D.new()
func _ready()->void:
	add_child(actor)
	var shape:=CollisionShape3D.new()
	var cap:=CapsuleShape3D.new()
	cap.radius=.28
	cap.height=1.65
	shape.shape=cap
	shape.position.y=.825
	actor.add_child(shape)
	actor.add_child(cam)
	cam.position.y=1.55
	cam.fov=70.
	cam.near=.04
	cam.far=380.
	actor.collision_layer=2
	actor.collision_mask=89
func begin_trip(_k):pass
func before_unload(_c):pass
func mount_interactions(_c,_f):pass
func commit_trip(c):
	actor.global_position=c.gate.global_position
	cam.rotation.x=c.gate.rotation.x
	var hit:=actor.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(actor.position+Vector3.UP,actor.position-Vector3.UP,1))
	print("SPAWN ",c.school," ",hit.get("position")," ",c.collision_info(hit))
	if not hit.is_empty():actor.position=hit.position+Vector3.UP*.004
	return true
