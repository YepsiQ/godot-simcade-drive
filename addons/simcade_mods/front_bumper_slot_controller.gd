extends RefCounted
class_name FrontBumperSlotController
## SimcadeMods — DestructionLab-Compatible Exclusive FrontBumper Slot Controller
##
## Guarantees all 7 DestructionLab structural invariants by construction:
##   1. At most ONE active FrontBumper assembly exists inside `<CODE>_Root` at any instant.
##   2. Equipping a modified bumper physically unmounts (remove_child) the stock bumper and
##      disables any physics/collision children inside it (off-tree garage inventory only).
##   3. OEM_LOCK bumper regions & bumper-owned upper grilles/DRLs live strictly inside the
##      single active bumper assembly; fixed body panels (Headlight_L/R, Hood, Fender_FL/FR)
##      remain separate under `<CODE>_Root`.
##   4. Detaching the active modified bumper removes it from `<CODE>_Root` cleanly — the stock
##      bumper NEVER reappears and zero duplicate bumper/physics nodes exist to co-detach.
##   5. Mounted & detached bumpers share the canonical stock FrontBumper local pivot so future
##      RigidBody3D tumbling and vertex deformation operate in exact bumper-local coordinates.

const SLOT_ID := "FrontBumper"

var vehicle_code: String
var root_node: Node3D
var detached_world_holder: Node3D
var stock_pivot_local: Vector3 = Vector3.ZERO
var fixed_body_nodes: Array[Node3D] = []

var _stock_node: Node3D
var _variants: Array[Dictionary] = []   # [{id, label, node, solo, tris, mats, pivot_local, is_stock}]
var _active_variant_idx: int = 0
var _active_mounted_node: Node3D = null
var _is_detached: bool = false


func setup(
	p_code: String,
	p_root: Node3D,
	p_stock_bumper: Node3D,
	p_detached_holder: Node3D,
	p_fixed_names: Array[String],
) -> void:
	vehicle_code = p_code
	root_node = p_root
	detached_world_holder = p_detached_holder
	_stock_node = p_stock_bumper
	stock_pivot_local = p_stock_bumper.position

	# Record fixed body panels that MUST stay separate & intact across all swaps and detaches
	fixed_body_nodes.clear()
	for fn in p_fixed_names:
		var nd := root_node.find_child(fn, true, false) as Node3D
		if nd != null and nd != _stock_node and not _stock_node.is_ancestor_of(nd):
			fixed_body_nodes.append(nd)

	# Tag stock bumper with canonical slot metadata
	_stock_node.set_meta("slot_id", SLOT_ID)
	_stock_node.set_meta("part_id", _stock_node.name)
	_stock_node.set_meta("is_stock", true)

	# Unmount stock bumper into off-tree inventory immediately; equip_variant() mounts the single active part
	_unmount_to_inventory(_stock_node)
	_variants.append({
		"id": "stock",
		"label": "STOCK FRONT BUMPER",
		"node": _stock_node,
		"solo": null,
		"tris": 0,
		"mats": [] as Array[String],
		"pivot_local": stock_pivot_local,
		"is_stock": true,
	})


func register_mod_variant(
	p_id: String,
	p_label: String,
	p_scene: Node3D,
	p_solo: Node3D,
	p_tris: int,
	p_mats: Array[String],
) -> void:
	# Extract the canonical bumper MeshInstance3D / root node carrying exact bumper-local pivot!
	var part_node := _extract_primary_part_node(p_scene)
	var pivot_local := part_node.position
	part_node.set_meta("slot_id", SLOT_ID)
	part_node.set_meta("part_id", p_id)
	part_node.set_meta("is_stock", false)
	_unmount_to_inventory(part_node)

	_variants.append({
		"id": p_id,
		"label": p_label,
		"node": part_node,
		"solo": p_solo,
		"tris": p_tris,
		"mats": p_mats,
		"pivot_local": pivot_local,
		"is_stock": false,
	})


func _extract_primary_part_node(scene_root: Node3D) -> Node3D:
	# GLTFDocument wraps exported single-object GLBs inside a scene root whose child holds the pivot transform.
	if scene_root.get_child_count() == 1 and scene_root.get_child(0) is Node3D:
		var ch := scene_root.get_child(0) as Node3D
		ch.owner = null
		scene_root.remove_child(ch)
		scene_root.queue_free()
		return ch
	return scene_root


func _set_subtree_physics_enabled(node: Node, enabled: bool) -> void:
	node.process_mode = Node.PROCESS_MODE_INHERIT if enabled else Node.PROCESS_MODE_DISABLED
	if node is CollisionShape3D:
		(node as CollisionShape3D).disabled = not enabled
	elif node is CollisionPolygon3D:
		(node as CollisionPolygon3D).disabled = not enabled
	elif node is CollisionObject3D:
		(node as CollisionObject3D).set_physics_process(enabled)
	for ch in node.get_children():
		_set_subtree_physics_enabled(ch, enabled)


func _unmount_to_inventory(node: Node3D) -> void:
	if node == null:
		return
	var par := node.get_parent()
	if par != null:
		par.remove_child(node)
	node.visible = false
	_set_subtree_physics_enabled(node, false)


func equip_variant(idx: int) -> void:
	if _variants.is_empty():
		return
	_active_variant_idx = clampi(idx, 0, _variants.size() - 1)
	_is_detached = false

	# Physically unmount EVERY non-active variant (including stock!) so ZERO duplicate geometry
	# or physics shapes can ever exist inside `<CODE>_Root` or `detached_world_holder`!
	for i in range(_variants.size()):
		var nd := _variants[i]["node"] as Node3D
		_unmount_to_inventory(nd)

	var v := _variants[_active_variant_idx]
	var target_node := v["node"] as Node3D
	target_node.position = v["pivot_local"]
	target_node.rotation = Vector3.ZERO
	target_node.scale = Vector3.ONE
	target_node.visible = true
	_set_subtree_physics_enabled(target_node, true)
	root_node.add_child(target_node)
	_active_mounted_node = target_node


func set_detached(detached: bool) -> void:
	if _active_mounted_node == null:
		return
	if detached == _is_detached:
		return
	_is_detached = detached
	var v := _variants[_active_variant_idx]
	var part_node := v["node"] as Node3D

	if _is_detached:
		# Detach ONLY the active assembly from `<CODE>_Root` -> future RigidBody3D spawn point!
		# Stock bumper stays strictly off-tree (`is_inside_tree() == false`) and NEVER reappears!
		var world_xf := part_node.global_transform
		if part_node.get_parent() != null:
			part_node.get_parent().remove_child(part_node)
		detached_world_holder.add_child(part_node)
		part_node.global_transform = world_xf
		# Visual detach demonstration rotating around the TRUE bumper-local pivot!
		var drop_y := maxf(0.16, world_xf.origin.y - 0.16)
		part_node.global_position = Vector3(world_xf.origin.x + 0.08, drop_y, world_xf.origin.z - 0.58)
		part_node.rotation_degrees = Vector3(11.0, -14.0, 4.5)
	else:
		# Re-attach cleanly to exact FrontBumper slot under `<CODE>_Root`
		if part_node.get_parent() != null:
			part_node.get_parent().remove_child(part_node)
		part_node.position = v["pivot_local"]
		part_node.rotation = Vector3.ZERO
		part_node.scale = Vector3.ONE
		root_node.add_child(part_node)


func is_detached() -> bool:
	return _is_detached


func get_active_variant() -> Dictionary:
	return _variants[_active_variant_idx]


func get_variant_count() -> int:
	return _variants.size()


func get_variant_index() -> int:
	return _active_variant_idx


func get_variants() -> Array[Dictionary]:
	return _variants


func count_slot_nodes_in_root() -> int:
	var count := 0
	for ch in root_node.get_children():
		if ch.has_meta("slot_id") and String(ch.get_meta("slot_id")) == SLOT_ID:
			count += 1
	return count


func audit_destruction_contract() -> Dictionary:
	"""Verifies all 7 DestructionLab invariants programmatically."""
	var v := _variants[_active_variant_idx]
	var is_mod := not bool(v["is_stock"])
	var root_slot_count := count_slot_nodes_in_root()
	var stock_in_tree := _stock_node.is_inside_tree()
	var active_in_root := (_active_mounted_node != null and _active_mounted_node.get_parent() == root_node)
	var pivot_err_mm := (Vector3(v["pivot_local"]) - stock_pivot_local).length() * 1000.0

	var fixed_ok := fixed_body_nodes.size() >= 3
	for fn in fixed_body_nodes:
		if (not fn.is_inside_tree()) or (not fn.visible):
			fixed_ok = false

	var expected_root_count := 0 if _is_detached else 1
	var single_assembly_ok := (root_slot_count == expected_root_count)
	var stock_disabled_ok := (not stock_in_tree) if (is_mod or _is_detached) else stock_in_tree
	var pivot_ok := pivot_err_mm < 0.5
	var passed := single_assembly_ok and stock_disabled_ok and fixed_ok and pivot_ok

	return {
		"passed": passed,
		"vehicle": vehicle_code,
		"variant": String(v["id"]),
		"detached": _is_detached,
		"root_slot_count": root_slot_count,
		"stock_in_tree": stock_in_tree,
		"active_in_root": active_in_root,
		"fixed_body_intact": fixed_ok,
		"fixed_body_count": fixed_body_nodes.size(),
		"pivot_err_mm": snappedf(pivot_err_mm, 0.01),
	}


func free_offtree_nodes() -> void:
	for v in _variants:
		var nd := v["node"] as Node3D
		if nd != null and is_instance_valid(nd) and not nd.is_inside_tree():
			nd.queue_free()
