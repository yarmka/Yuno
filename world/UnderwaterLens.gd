extends Node
## Water on the player's camera (shader: world/underwater_lens.gdshader). Works in the sea AND in lakes / rivers (it asks WaterQuery, not the sea).
##
##   * camera under the surface  -> murky water: the further away, the darker / greener / foggier (not clear like air), light fades with depth,
##   * camera comes out          -> a sheet of water runs off the lens, then real drops stay on it.
##   * drying                    -> drops shrink and vanish one by one (about DRY_TIME s in still air; faster when the camera moves fast).
##   * shaking / turning / speed -> drops lurch against the movement, jiggle, and the wetness is shed: a hard shake blows many of them away.
##
## Created by PlayerSetup (local player only). SeaController skips its old flat blue overlay while this node exists (group "underwater_lens").

const SHADER: Shader = preload("res://world/underwater_lens.gdshader")
const WaterQuery = preload("res://world/WaterQuery.gd")

const DRY_TIME: float = 50.0        # s for a soaked lens to dry in still air (moving air / running dries it faster, ~25 s)
const FILM_TIME: float = 2.2        # s for the sheet of water to run off
const SEA_VISIBILITY: float = 16.0  # m you can see under water in the sea
const LAKE_VISIBILITY: float = 9.0  # m in a lake / river (murkier)

var _player: Node3D = null
var _cam: Camera3D = null
var _mesh: MeshInstance3D = null
var _mat: ShaderMaterial = null

var _under: float = 0.0
var _wet: float = 0.0
var _film: float = 0.0

var _shake: float = 0.0
var _push: Vector2 = Vector2.ZERO
var _was_under: bool = false

var _have_prev: bool = false
var _prev_q: Quaternion = Quaternion.IDENTITY
var _prev_pos: Vector3 = Vector3.ZERO
var _prev_vel: Vector3 = Vector3.ZERO

var _env_t: float = 0.0
var _sun_light: float = 1.0
var _gray: float = 0.0
var _wc: Node = null


func setup(player: Node3D, cam: Camera3D) -> void:
	_player = player
	_cam = cam
	add_to_group("underwater_lens")
	_mesh = MeshInstance3D.new()
	_mesh.name = "UnderwaterLensQuad"
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	_mesh.mesh = quad
	_mesh.extra_cull_margin = 16384.0       # the vertex shader pins the quad to the screen: never let culling drop it
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.render_priority = 127              # drawn last: it lays colour OVER the sea instead of hiding it
	_mesh.material_override = _mat
	_mesh.visible = false
	cam.add_child(_mesh)


## Metres the point is under the water surface (negative = above it). -1000 = no water here.
func _depth_at(p: Vector3) -> float:
	if not WaterQuery.lake_mode():
		if not WaterQuery.has_rect or WaterQuery.slab_distance(p) <= 1.0:
			return -1000.0      # same rule as SeaController: the sea only counts beyond the city slab
	var sy: float = WaterQuery.surface_y(p)
	if sy <= WaterQuery.NO_WATER * 0.5:
		return -1000.0
	return sy - p.y


func _process(delta: float) -> void:
	if _cam == null or not is_instance_valid(_cam) or _mesh == null or delta <= 0.0001:
		return
	var cp: Vector3 = _cam.global_position

	# ---- how fast the camera moves / turns / jolts ----
	var q: Quaternion = _cam.global_basis.orthonormalized().get_rotation_quaternion()
	var vel: Vector3 = Vector3.ZERO
	var turn: Vector2 = Vector2.ZERO
	var jolt: float = 0.0
	if _have_prev:
		vel = (cp - _prev_pos) / delta
		if vel.length() > 80.0:
			vel = Vector3.ZERO              # teleport / respawn, not a speed
		var e: Vector3 = (_prev_q.inverse() * q).get_euler()
		turn = Vector2(e.y, e.x) / delta
		jolt = clampf(((vel - _prev_vel) / delta).length() / 60.0, 0.0, 1.0)
	_prev_q = q
	_prev_pos = cp
	_prev_vel = vel
	_have_prev = true
	var spd: float = vel.length()
	var rot: float = minf(turn.length(), 20.0)

	var shake_t: float = maxf(jolt, maxf(clampf(rot / 6.0, 0.0, 1.0) * 0.8, clampf(spd / 14.0, 0.0, 1.0) * 0.5))
	_shake = lerpf(_shake, shake_t, 1.0 - exp(-(20.0 if shake_t > _shake else 2.0) * delta))

	# the drops lurch against the turn and settle back
	var p_t: Vector2 = (turn * 0.012).limit_length(0.05)
	var p_rate: float = 18.0 if p_t.length() > _push.length() else 5.0
	_push = _push.lerp(p_t, 1.0 - exp(-p_rate * delta))

	# ---- in / out of the water ----
	var depth: float = _depth_at(cp)
	var target: float = smoothstep(0.0, 0.12, depth) if depth > -500.0 else 0.0
	_under = lerpf(_under, target, 1.0 - exp(-16.0 * delta))
	var is_under: bool = _under > 0.5
	_was_under = is_under   # no drops / film / bubbles on the lens any more: _wet and _film stay 0

	# ---- is anything to draw? only the camera of the player gets it ----
	var need: bool = _under > 0.003 or _wet > 0.003 or _film > 0.003
	var mine: bool = _cam.is_current() and _cam.is_inside_tree()
	var show: bool = need and mine
	if _mesh.visible != show:
		_mesh.visible = show
	if not show:
		return

	_env_t -= delta
	if _env_t <= 0.0:
		_env_t = 0.25
		_read_environment()

	var lake: bool = WaterQuery.lake_mode()
	var col: Color = Color(0.04, 0.20, 0.17) if lake else Color(0.03, 0.22, 0.30)
	col = col.lerp(Color(0.10, 0.15, 0.16), _gray * 0.8)
	_mat.set_shader_parameter("under", _under)
	_mat.set_shader_parameter("cam_depth", maxf(depth, 0.0))
	_mat.set_shader_parameter("visibility", (LAKE_VISIBILITY if lake else SEA_VISIBILITY) * (1.0 - 0.3 * _gray))
	_mat.set_shader_parameter("water_col", Color(col.r, col.g, col.b, 1.0))
	_mat.set_shader_parameter("sun_light", _sun_light)
	_mat.set_shader_parameter("wet", _wet)
	_mat.set_shader_parameter("film", _film)
	_mat.set_shader_parameter("push", _push)
	_mat.set_shader_parameter("shake", _shake)
	var wy: float = WaterQuery.flat_y(cp)
	_mat.set_shader_parameter("water_y", wy if wy > WaterQuery.NO_WATER * 0.5 else -1000.0)
	_mat.set_shader_parameter("sky_tint", Color(0.60, 0.75, 1.0).lerp(Color(0.55, 0.58, 0.62), _gray) * _sun_light)


func _read_environment() -> void:
	var dn: Node = get_tree().get_first_node_in_group("day_night")
	var sd: Variant = dn.call("sun_direction") if (dn != null and dn.has_method("sun_direction")) else null
	if sd is Vector3:
		_sun_light = clampf((sd as Vector3).y * 1.6 + 0.35, 0.18, 1.0)
	if _wc == null or not is_instance_valid(_wc):
		_wc = get_tree().get_first_node_in_group("weather_controller")
	if _wc != null:
		var g: Variant = _wc.get("_gray")
		if g != null:
			_gray = clampf(float(g), 0.0, 1.0)
