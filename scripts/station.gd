class_name Station
extends RefCounted
## One physical work place in the room. The hub moves the camera to `view()` and hands the station a side panel.
## All positions are room centimetres (the room is drawn at 1 / Workbench.KIT_SCALE).

var hub: StationHub


func title() -> String:
	return ""


## [target cm, distance cm, yaw, pitch, nearest cm, furthest cm]
func view() -> Array:
	return [Vector3.ZERO, 200.0, PI, 0.4, 50.0, 400.0]


func enter(_arg: Variant) -> void:
	pass


func exit() -> void:
	pass


## Fill the side panel (called again after anything changes).
func panel(_box: VBoxContainer) -> void:
	pass


## A left click in the 3D view.
func click(_pos: Vector2) -> void:
	pass


func process(_dt: float) -> void:
	pass


## Width kept free for the side panel, so the camera can centre the work in what is left.
func panel_width() -> float:
	return 320.0


func cm(v: Vector3) -> Vector3:
	return v / Workbench.KIT_SCALE


## Where a camera ray first meets a box given in centimetres, or -1.
func ray_cm(pos: Vector2, box: AABB) -> float:
	var cam := hub.rig.camera
	var from := cam.project_ray_origin(pos)
	var hit = AABB(box.position / Workbench.KIT_SCALE, box.size / Workbench.KIT_SCALE).intersects_ray(from, cam.project_ray_normal(pos))
	return -1.0 if hit == null else from.distance_to(hit)
