@tool
extends EditorPlugin

const MENU := "Check SimcadeDrive Setup"
const EXPECTED := {
	"physics/3d/physics_engine": "Jolt Physics",
	"physics/common/physics_ticks_per_second": 120,
	"physics/common/physics_interpolation": true,
}

var _report: AcceptDialog

func _enter_tree() -> void:
	_report = AcceptDialog.new()
	_report.title = "SimcadeDrive Setup"
	add_child(_report)
	add_tool_menu_item(MENU, _show_settings)

func _exit_tree() -> void:
	remove_tool_menu_item(MENU)
	_report.queue_free()

func _show_settings() -> void:
	var lines := PackedStringArray()
	for key: String in EXPECTED:
		var current: Variant = ProjectSettings.get_setting(key)
		if current != EXPECTED[key]:
			lines.append("%s  →  %s  (current value: %s)" % [key, EXPECTED[key], current])
	if lines.is_empty():
		_report.dialog_text = "Jolt Physics, 120 Hz and physics interpolation are enabled."
	else:
		_report.dialog_text = "Recommended project settings\n\n" + "\n".join(lines)
	_report.popup_centered()
