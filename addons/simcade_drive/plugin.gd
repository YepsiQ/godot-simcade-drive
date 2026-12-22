@tool
extends EditorPlugin

const MENU := "Check SimcadeDrive Setup"
const REQUIRED := {
	"physics/3d/physics_engine": "Jolt Physics",
	"physics/common/physics_ticks_per_second": 120,
	"physics/common/physics_interpolation": true,
}
const RECOMMENDED_JOLT := {
	"physics/jolt_physics_3d/simulation/use_enhanced_internal_edge_removal": true,
	"physics/jolt_physics_3d/queries/use_enhanced_internal_edge_removal": true,
	"physics/jolt_physics_3d/motion_queries/use_enhanced_internal_edge_removal": true,
}

var _report: AcceptDialog


func _enter_tree() -> void:
	_report = AcceptDialog.new()
	_report.title = "SimcadeDrive Setup Check"
	add_child(_report)
	add_tool_menu_item(MENU, _show_settings)


func _exit_tree() -> void:
	remove_tool_menu_item(MENU)
	if is_instance_valid(_report):
		_report.queue_free()


func _show_settings() -> void:
	var missing_required := PackedStringArray()
	for key: String in REQUIRED:
		var current: Variant = ProjectSettings.get_setting(key)
		if current != REQUIRED[key]:
			missing_required.append("%s  ->  %s  (current: %s)" % [key, REQUIRED[key], current])

	var missing_jolt := PackedStringArray()
	for key: String in RECOMMENDED_JOLT:
		if ProjectSettings.has_setting(key):
			var current: Variant = ProjectSettings.get_setting(key)
			if current != RECOMMENDED_JOLT[key]:
				missing_jolt.append("%s  ->  %s  (current: %s)" % [key, RECOMMENDED_JOLT[key], current])

	if missing_required.is_empty() and missing_jolt.is_empty():
		_report.dialog_text = "All required and recommended SimcadeDrive settings are configured (Jolt Physics, 120 Hz, Physics Interpolation, and Jolt Enhanced Internal Edge Removal)."
	else:
		var sections := PackedStringArray()
		if not missing_required.is_empty():
			sections.append("Required settings:\n" + "\n".join(missing_required))
		if not missing_jolt.is_empty():
			sections.append("Recommended Jolt seam settings:\n" + "\n".join(missing_jolt))
		_report.dialog_text = "\n\n".join(sections)
	_report.popup_centered()
