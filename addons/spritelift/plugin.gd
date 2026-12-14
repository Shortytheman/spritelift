@tool
extends EditorPlugin

const Dock := preload("editor/dock.gd")

var _dock: Control


func _enter_tree() -> void:
	_dock = Dock.new()
	_dock.name = "Spritelift"
	# Next to Scene/Import: the Inspector side often has no room left for another tab.
	add_control_to_dock(DOCK_SLOT_LEFT_UL, _dock)


func _exit_tree() -> void:
	if _dock:
		remove_control_from_docks(_dock)
		_dock.queue_free()
		_dock = null
