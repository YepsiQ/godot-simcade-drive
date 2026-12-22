extends RefCounted
class_name ModularSlotController
## SimcadeMods — Universal DestructionLab Exclusive Modular Slot Controller
##
## Supports any independent vehicle modification slot (`FrontBumper`, `RearBumper`,
## `SideSkirt_L`, `SideSkirt_R`, `Spoiler`):
##   - At most ONE active assembly exists inside `mount_parent` for `slot_id` at any instant.
##   - Equipping a modified part physically removes the stock node (if any) from the scene tree
##     into off-tree inventory with `PROCESS_MODE_DISABLED` and disabled collision/physics.
##   - Detaching the active part detaches ONLY that single part around its exact canonical local
##     pivot — the stock part NEVER reappears, fixed body panels remain intact, and Left/Right
##     side skirts detach completely independently!

var slot_id: String
var vehicle_code: String
var mount_parent: Node3D
var detached_world_holder: Node3D
var detach_offset: Vector3 = Vector3(0.0, 0.0, 0.55)
var detach_rot_deg: Vector3 = Vector3(-10.0, 14.0, -4.0)
var clamp_ground_y: float = 0.14
var has_stock_node: bool = false
var stock_pivot_local: Vector3 = Vector3.ZERO
var fixed_body_nodes: Array[Node3D] = []

var _stock_node: Node3D = null
var _extra_stock_replaced: Array[Node3D] = []
var _variants: Array[Dictionary] = []
var _active_variant_idx: int = 0
var _active_mounted_node: Node3D = null
var _is_detached: bool = false


func setup(
	p_slot_id: String,
	p_code: String,
	p_mount_parent: Node3D,
	p_stock_node: Node3D,
	p_detached_holder: Node3D,
	p_fixed_nodes: Array[Node3D],
	p_detach_offset: Vector3,
	p_detach_rot_deg: Vector3,
	p_clamp_y: float = 0.14,
	p_stock_label: String = "STOCK",
	p_extra_replaced: Array[Node3D] = [],
) -> void:
	slot_id = p_slot_id
	vehicle_code = p_code
	mount_parent = p_mount_parent
	detached_world_holder = p_detached_holder
	fixed_body_nodes = p_fixed_nodes
	detach_offset = p_detach_offset
	detach_rot_deg = p_detach_rot_deg
	clamp_ground_y = p_clamp_y
	_stock_node = p_stock_node
	has_stock_node = (p_stock_node != null)
	_extra_stock_replaced = p_extra_replaced

	if _stock_node != null:
		stock_pivot_local = _stock_node.position
		_stock_node.set_meta("slot_id", slot_id)
		_stock_node.set_meta("part_id", _stock_node.name)
		_stock_node.set_meta("is_stock", true)
		_unmount_to_inventory(_stock_node)
	for ex in _extra_stock_replaced:
		if ex != null:
			_unmount_to_inventory(ex)

	_variants.append({
		"id": "stock",
		"label": p_stock_label,
		"node": _stock_node,
		"tris": 0,
		"pivot_local": stock_pivot_local,
		"is_stock": true,
	})


func register_mod_variant(
	p_id: String,
	p_label: String,
	p_scene: Node3D,
	p_tris: int,
) -> void:
	var part_node := _extract_primary_part_node(p_scene)
	var pivot_local := part_node.position
	if not has_stock_node and _variants.size() == 1:
		stock_pivot_local = pivot_local
	part_node.set_meta("slot_id", slot_id)
	part_node.set_meta("part_id", p_id)
	part_node.set_meta("is_stock", false)
	_unmount_to_inventory(part_node)

	_variants.append({
		"id": p_id,
		"label": p_label,
		"node": part_node,
		"tris": p_tris,
		"pivot_local": pivot_local,
		"is_stock": false,
	})


func _extract_primary_part_node(scene_root: Node3D) -> Node3D:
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

	for i in range(_variants.size()):
		var nd := _variants[i]["node"] as Node3D
		_unmount_to_inventory(nd)
	for ex in _extra_stock_replaced:
		_unmount_to_inventory(ex)

	var v := _variants[_active_variant_idx]
	var target_node := v["node"] as Node3D
	_active_mounted_node = target_node
	if target_node == null:
		return

	target_node.position = v["pivot_local"]
	target_node.rotation = Vector3.ZERO
	target_node.scale = Vector3.ONE
	target_node.visible = true
	_set_subtree_physics_enabled(target_node, true)
	mount_parent.add_child(target_node)
	if bool(v["is_stock"]):
		for ex in _extra_stock_replaced:
			if ex != null:
				ex.visible = true
				_set_subtree_physics_enabled(ex, true)
				mount_parent.add_child(ex)


func set_detached(detached: bool) -> void:
	if _active_mounted_node == null:
		_is_detached = false
		return
	if detached == _is_detached:
		return
	_is_detached = detached
	var v := _variants[_active_variant_idx]
	var part_node := v["node"] as Node3D

	if _is_detached:
		var world_xf := part_node.global_transform
		if part_node.get_parent() != null:
			part_node.get_parent().remove_child(part_node)
		detached_world_holder.add_child(part_node)
		part_node.global_transform = world_xf
		var new_y := maxf(clamp_ground_y, world_xf.origin.y + detach_offset.y)
		part_node.global_position = Vector3(world_xf.origin.x + detach_offset.x, new_y, world_xf.origin.z + detach_offset.z)
		part_node.rotation_degrees = detach_rot_deg
	else:
		if part_node.get_parent() != null:
			part_node.get_parent().remove_child(part_node)
		part_node.position = v["pivot_local"]
		part_node.rotation = Vector3.ZERO
		part_node.scale = Vector3.ONE
		mount_parent.add_child(part_node)


func is_detached() -> bool:
	return _is_detached


func get_active_variant() -> Dictionary:
	return _variants[_active_variant_idx]


func get_variant_index() -> int:
	return _active_variant_idx


func get_variant_count() -> int:
	return _variants.size()


func count_slot_nodes_in_parent() -> int:
	var count := 0
	for ch in mount_parent.get_children():
		if ch.has_meta("slot_id") and String(ch.get_meta("slot_id")) == slot_id:
			count += 1
	return count


func audit_contract() -> Dictionary:
	var v := _variants[_active_variant_idx]
	var is_mod := not bool(v["is_stock"])
	var parent_count := count_slot_nodes_in_parent()
	var stock_in_tree := (_stock_node != null and _stock_node.is_inside_tree())
	var expected_parent_count := 0 if (_is_detached or _active_mounted_node == null) else 1
	var single_ok := (parent_count == expected_parent_count)

	var stock_ok := true
	if _stock_node != null:
		if is_mod:
			stock_ok = not stock_in_tree
		else:
			stock_ok = (_stock_node.get_parent() == detached_world_holder) if _is_detached else (_stock_node.get_parent() == mount_parent)

	var pivot_err_mm := 0.0
	if _active_mounted_node != null:
		pivot_err_mm = (Vector3(v["pivot_local"]) - stock_pivot_local).length() * 1000.0
	var pivot_ok := pivot_err_mm < 0.6

	var fixed_ok := true
	for fn in fixed_body_nodes:
		if (not fn.is_inside_tree()) or (not fn.visible):
			fixed_ok = false

	return {
		"passed": single_ok and stock_ok and pivot_ok and fixed_ok,
		"slot": slot_id,
		"variant": String(v["id"]),
		"detached": _is_detached,
		"parent_count": parent_count,
		"stock_in_tree": stock_in_tree,
		"pivot_err_mm": snappedf(pivot_err_mm, 0.01),
		"fixed_ok": fixed_ok,
	}


func free_offtree_nodes() -> void:
	for v in _variants:
		var nd := v["node"] as Node3D
		if nd != null and is_instance_valid(nd) and not nd.is_inside_tree():
			nd.queue_free()
	for ex in _extra_stock_replaced:
		if ex != null and is_instance_valid(ex) and not ex.is_inside_tree():
			ex.queue_free()
