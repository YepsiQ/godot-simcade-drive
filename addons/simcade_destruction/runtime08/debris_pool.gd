extends Node

# Pool only physics proxies. Meshes always belong to their original vehicle.
const LIMIT := [18,6]
var busy := {}
var idle := [[],[]]
var observer := Vector3.ZERO
var reused := 0

func lend(car, part, wheel := false) -> RigidBody3D:
	var kind := int(wheel)
	var count := 0
	var victim: RigidBody3D
	var best := -1.0
	for r: RigidBody3D in busy:
		var e: Dictionary = busy[r]
		if e.kind!=kind:
			continue
		count += 1
		var distance := r.global_position.distance_to(observer)+float(e.age)
		if distance>best:
			best = distance
			victim = r
	if count>=LIMIT[kind]:
		retire(victim)
	var body: RigidBody3D
	if not idle[kind].is_empty():
		body = idle[kind].pop_back()
		reused += 1
	else:
		body = preload("res://addons/simcade_destruction/debris.gd").new() if wheel else preload("res://addons/simcade_destruction/contact_actor.gd").new()
		body.add_child(CollisionShape3D.new())
	busy[body] = {"car":car,"item":part,"kind":kind,"age":0.0}
	body.freeze = false
	body.sleeping = false
	return body

func recycle(r: RigidBody3D) -> void:
	if not busy.has(r):
		return
	var kind: int = busy[r].kind
	busy.erase(r)
	if is_instance_valid(r._sink):
		r._sink.release_source(r)
	r.unlisten()
	r.collision_layer = 0
	r.collision_mask = 0
	for excluded in r.get_collision_exceptions():
		if is_instance_valid(excluded):
			r.remove_collision_exception_with(excluded)
	r.get_parent().remove_child(r)
	idle[kind].append(r)

func retire(r: RigidBody3D) -> void:
	var e: Dictionary = busy[r]
	var car = e.car
	var part = e.item
	if e.kind==1:
		part.tire.reparent(car.parking,false)
		part.wheel.reparent(car.parking,false)
		part.loose = car.parking
	else:
		part.mount.reparent(car.parking,false)
		part.debris = null
		if part._controller:
			part._controller.detached_world_holder = car.parking
		car.field.drop(part._snapshot_index)
		car.structure.field.drop(part._snapshot_index)
	recycle(r)

func release_car(car) -> void:
	for r in busy.keys():
		if busy[r].car==car:
			retire(r)

func step(dt: float, eye: Vector3, far: float) -> void:
	observer = eye
	for r: RigidBody3D in busy.keys():
		var entry: Dictionary = busy[r]
		entry.age += dt
		var distance := r.global_position.distance_to(eye)
		if distance>far or (entry.age>12 and distance>far*0.52):
			retire(r)
		elif distance>far*0.40 and entry.age>1 and r.linear_velocity.length_squared()<0.09:
			r.sleeping = true

func _exit_tree() -> void:
	for group in idle:
		for r in group:
			r.free()
		group.clear()
	busy.clear()
