class_name OsApp
extends RefCounted
## One HobbyOS application. `build` fills the window; `back` steps out of a sub-page (false: close the app).

var os: HobbyOs


func title() -> String:
	return ""


func build(_root: VBoxContainer) -> void:
	pass


func back() -> bool:
	return false


func hub() -> StationHub:
	return os.pc.hub


func eco() -> Economy:
	return os.pc.hub.eco


func col() -> Collection:
	return os.pc.hub.col
