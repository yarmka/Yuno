extends Node3D
## FLIGHT TEST (open HelicopterPreview.tscn and press F6). The helicopter is piloted from the start (section 3 will do this when the player sits in).
## ENGINE IS OFF until you press Space (the lift button).  W/S pitch   Q/E strafe   A/D turn   Space climb   C / Ctrl descend.  Wait ~3 s for the rotor to spin up. Chase camera + small HUD.

const CAM_DIST := 15.0

@onready var _heli: HelicopterVehicle = $Helicopter
@onready var _cam: Camera3D = $Camera3D
var _hud: Label


func _ready() -> void:
	_heli.set_piloted(true)
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(24, 20)
	_hud.add_theme_font_size_override("font_size", 22)
	_hud.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud.add_theme_constant_override("outline_size", 6)
	layer.add_child(_hud)
	_spawn_landmarks()


func _spawn_landmarks() -> void:
	# visual only: pillars around so you can feel the speed
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.75, 0.45, 0.25)
	for i in 70:
		var p := Vector2(rng.randf_range(-170.0, 170.0), rng.randf_range(-170.0, 170.0))
		if p.length() < 25.0:
			continue
		var h := rng.randf_range(4.0, 40.0)
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(rng.randf_range(3.0, 9.0), h, rng.randf_range(3.0, 9.0))
		m.mesh = bm
		m.material_override = mat
		m.position = Vector3(p.x, h * 0.5, p.y)
		add_child(m)


var _cam_yaw := PI           # free camera: orbit angles around the helicopter, independent of its body
var _cam_pitch := 0.28


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and e.button_mask != 0:
		_cam_yaw -= e.relative.x * 0.005
		_cam_pitch = clampf(_cam_pitch + e.relative.y * 0.005, -1.5, 1.5)
	elif e is InputEventScreenDrag:
		_cam_yaw -= e.relative.x * 0.005
		_cam_pitch = clampf(_cam_pitch + e.relative.y * 0.005, -1.5, 1.5)


func _process(delta: float) -> void:
	_cam_yaw += (float(Input.is_physical_key_pressed(KEY_LEFT)) - float(Input.is_physical_key_pressed(KEY_RIGHT))) * 1.8 * delta
	_cam_pitch = clampf(_cam_pitch + (float(Input.is_physical_key_pressed(KEY_UP)) - float(Input.is_physical_key_pressed(KEY_DOWN))) * 1.2 * delta, -1.5, 1.5)
	var xf := _heli.global_transform
	var target := xf.origin + Vector3.UP * 2.0
	var dir := Vector3(sin(_cam_yaw) * cos(_cam_pitch), sin(_cam_pitch), cos(_cam_yaw) * cos(_cam_pitch))
	_cam.global_position = target + dir * CAM_DIST
	_cam.look_at(target, Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD)
	_hud.text = "%s\nSPEED %d km/h    ALT %d m    ROTOR %d%%\nSpace = LIFT (starts the engine)   C/Ctrl descend   W/S forward/back  A/D left/right (towards where the camera looks)\nQ/E turn nose   Mouse drag / arrow keys = free camera" % [
		("WRECKED - request a new helicopter" if _heli.wrecked else ("LIFT CUT (upside down) - level it to recover" if _heli.lift_cut else ("ENGINE ON" if _heli.engine_on else "ENGINE OFF - press Space (lift) to start"))),
		int(_heli.speed_kmh()), int(_heli.height_above_ground()) if _heli.height_above_ground() < 900.0 else int(_heli.altitude()), int(_heli.rotor_power * 100.0)]
