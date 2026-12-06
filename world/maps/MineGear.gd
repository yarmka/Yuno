extends Node
## The miner's gear (section 6): helmet + helmet lamp, pickaxe in the right hand, and the pickaxe swing.
## Added by MineBuilder.gd (child "Gear"). Replaces the temporary camera lamp of section 3.
##
## * While the local player is inside a cave (MineState.listeners) the helmet is put on the Head bone and the pickaxe in the right
##   hand (BoneAttachment3D on the player's animation skeleton: the same skeleton that SwatRetarget copies to the visible body).
##   Outside they are removed again.
## * The helmet lamp (SpotLight3D + a small OmniLight3D) sits at the helmet's lamp and points where the camera looks. In the first
##   person camera (head scaled to 0) it simply uses the camera position.
## * MineGear.swing() -> bool starts one swing: Player.play_mine_swing() plays the clip "mine" (assets/animations/mine.fbx, Mixamo
##   "Action - mining", 0.9 s) and at HIT_AT of the swing the hit is given to the veins (MineVeins.swing()).
##   ui/TouchControls.gd calls it from the pickaxe button (section 7: the run button inside a cave; hold = keep swinging).
##   Desktop test: hold E.
##
## Orientation / placement are measured from the skeleton's REST pose (T-pose) so no bone axes are guessed:
##   U = up, F = forward (heel -> toe), the hand's knuckle line runs along F in the T-pose (palm down, thumb forward).
##   pickaxe: handle = F (head forward), blade axis = U, grip = the palm (middle of Hand and HandMiddle1), grip point on the handle
##   at PICK_GRIP of its length.   helmet: model +X (the lamp side) = F, +Y = U.
## NOT TESTED IN THE ENGINE. Every number that may need a look in the game is a const in the "tuning" block.
## Assets (missing file = a simple built-in shape is used instead): res://assets/mine/mining_pick.glb, res://assets/mine/miners_helmet.glb

const MineState = preload("res://world/maps/MineState.gd")
const MineVeins = preload("res://world/maps/MineVeins.gd")
const MineBagHud = preload("res://world/maps/MineBagHud.gd")

const PICK_GLB: String = "res://assets/mine/mining_pick.glb"
const HELMET_GLB: String = "res://assets/mine/miners_helmet.glb"

# ------------------------------------------------------------------ tuning
const HIT_AT: float = 0.16             # fraction of the swing at which the pick hits: in mine.fbx the strike lands at 0.14 s of 0.9 s (fast chop, then a slow pull-back)
const PICK_LEN: float = 0.95           # pickaxe length (m), handle end to the top of the head
const PICK_GRIP: float = 0.14          # where the hand holds the handle: fraction of PICK_LEN from the bottom end
const PICK_ROLL_DEG: float = 0.0       # turn the pick about its handle (degrees) if the blade sits wrong in the hand
const PICK_SHIFT := Vector3.ZERO       # extra shift of the pick in the HAND frame (m): x = along F, y = up, z = right
const HELMET_LEN: float = 0.32         # helmet length front-back (m)
const HELMET_BELOW_CROWN: float = 0.10 # the helmet's bottom edge sits this far below the crown of the head (m)
const HELMET_BACK: float = 0.0         # shift the helmet backwards (m)
const LAMP_RANGE: float = 30.0
const LAMP_ANGLE: float = 40.0
const LAMP_ENERGY: float = 3.2
const LAMP_FILL_RANGE: float = 6.0
const LAMP_FILL_ENERGY: float = 0.6
const LAMP_COLOR := Color(1.0, 0.95, 0.82)
const PUPPET_LAMP_RANGE: float = 9.0     # the light of ANOTHER player's helmet (multiplayer): short and soft, one omni light
const PUPPET_LAMP_ENERGY: float = 1.2

static var _inst: Node = null
static var _pick_flip: bool = false        # the pick sat backwards in the hand (head towards the body at the impact): measured once, then used for every pick
static var _pick_checked: bool = false
var _pick_model: Node3D = null
var _pick_bounds := AABB()
var _pick_grip_pt := Vector3.ZERO

## Multiplayer (LanNet): the same helmet + pickaxe on the body of ANOTHER player while he is in a cave. A puppet gear has no lamp,
## no swing and no key input: it only puts the helmet / pickaxe on the skeleton of its parent (the remote player).
var _puppet: bool = false

var _player: Node3D = null
var _skel: Skeleton3D = null
var _on: bool = false
var _helmet: Node3D = null
var _helm_attach: BoneAttachment3D = null
var _pick_attach: BoneAttachment3D = null
var _lamp_local := Vector3.ZERO       # lamp position in the helmet model's space
var _lamp: SpotLight3D = null
var _fill: OmniLight3D = null
var _hit_t: float = -1.0              # seconds until the pick hits (-1 = no swing running)


static func attach_puppet(av: Node3D) -> void:
	if av == null or not is_instance_valid(av) or av.has_meta("mine_gear_node"):
		return
	var g: Node = (load("res://world/maps/MineGear.gd") as GDScript).new()
	g.set("_puppet", true)
	g.name = "MineGearPuppet"
	av.set_meta("mine_gear_node", g)
	av.add_child(g)


static func detach_puppet(av: Node3D) -> void:
	if av == null or not is_instance_valid(av) or not av.has_meta("mine_gear_node"):
		return
	var g: Variant = av.get_meta("mine_gear_node")
	av.remove_meta("mine_gear_node")
	if g is Node and is_instance_valid(g):
		(g as Node).queue_free()


func _ready() -> void:
	if _puppet:
		_equip()
		return
	_inst = self
	MineState.listeners.append(_on_mine_changed)
	if MineState.is_inside():
		_equip()


func _exit_tree() -> void:
	MineState.listeners.erase(_on_mine_changed)
	_unequip()
	if _inst == self:
		_inst = null


## Turns the pick 180 degrees about the blade axis around the grip point: the head and the handle end swap sides.
func _flip_pick() -> void:
	if _pick_model == null or not is_instance_valid(_pick_model):
		return
	var rot := Basis(Vector3(1.0, 0.0, 0.0), PI)
	var around := Transform3D(rot, _pick_grip_pt - rot * _pick_grip_pt)
	_pick_model.transform = _pick_model.transform * around


## At the first impact: the head of a pickaxe must be the part that is FARTHER from the body (it is swung out and down in front of the player).
## If the head is nearer to the body than the handle end, the pick is backwards in the hand: flip it (once, for every pick from then on).
func _check_pick_orientation() -> void:
	if _pick_checked or _pick_model == null or not is_instance_valid(_pick_model) or _player == null:
		return
	_pick_checked = true
	var cx: float = _pick_bounds.get_center().x
	var cz: float = _pick_bounds.get_center().z
	var tip: Vector3 = _pick_model.global_transform * Vector3(cx, _pick_bounds.end.y, cz)
	var butt: Vector3 = _pick_model.global_transform * Vector3(cx, _pick_bounds.position.y, cz)
	var me: Vector3 = _player.global_position
	var d_tip: float = Vector2(tip.x - me.x, tip.z - me.z).length()
	var d_butt: float = Vector2(butt.x - me.x, butt.z - me.z).length()
	if d_tip < d_butt - 0.05:
		_pick_flip = true
		_flip_pick()


## Starts one pickaxe swing. false = it cannot start now (not in a cave, already swinging, in the air, swimming ...).
static func swing() -> bool:
	if _inst == null or not is_instance_valid(_inst):
		return false
	return bool(_inst.call("_start_swing"))


func _on_mine_changed(id: String) -> void:
	if id.is_empty():
		_unequip()
	else:
		_equip()


func _process(delta: float) -> void:
	if _puppet:
		if _helmet != null and is_instance_valid(_helmet) and _fill != null:
			_fill.global_position = _helmet.global_transform * _lamp_local
			_fill.visible = true
		return
	if not _on:
		return
	if Input.is_physical_key_pressed(KEY_E):   # desktop test key (the phone uses the pickaxe button of ui/TouchControls.gd)
		_start_swing()
	if _hit_t >= 0.0:
		_hit_t -= delta
		if _hit_t <= 0.0:
			_hit_t = -1.0
			_check_pick_orientation()
			var r: Dictionary = MineVeins.swing()
			if bool(r.get("full", false)) or (bool(r.get("broken", false)) and int(r.get("taken", 0)) < int(r.get("drop", 0))):
				MineBagHud.notify_full()   # the bag is full (swing refused) or the last piece did not fit (section 8)
	_update_lamp()


func _start_swing() -> bool:
	if not _on or _hit_t >= 0.0 or _player == null or not _player.has_method("play_mine_swing"):
		return false
	var t: float = float(_player.call("play_mine_swing"))
	if t <= 0.0:
		return false
	var lan := get_tree().get_first_node_in_group("lan_net")   # multiplayer: the others see my swing
	if lan != null and lan.has_method("send_mine_swing"):
		lan.call("send_mine_swing")
	_hit_t = t * HIT_AT
	return true


# ───────────────────────────── put on / take off ─────────────────────────────

func _equip() -> void:
	if _on:
		return
	_on = true   # the lamp works even if the gear cannot be shown
	_player = (get_parent() as Node3D) if _puppet else (get_tree().get_first_node_in_group("player") as Node3D)
	if _player == null:
		return
	_skel = _player.get("_target_skeleton") as Skeleton3D
	if _skel == null:
		return
	var f: Dictionary = _frame()
	if f.is_empty():
		push_warning("MineGear: the skeleton has no Hips / Head / foot bones, gear not shown (the lamp still works).")
		return
	# no helmet and no helmet lamp any more: the cave is lit by its own lanterns (MineBuilder)
	_make_pick(f)


func _unequip() -> void:
	_on = false
	_hit_t = -1.0
	if _helm_attach != null and is_instance_valid(_helm_attach):
		_helm_attach.queue_free()
	if _pick_attach != null and is_instance_valid(_pick_attach):
		_pick_attach.queue_free()
	_helm_attach = null
	_pick_attach = null
	_helmet = null
	if _lamp != null:
		_lamp.visible = false
	if _fill != null:
		_fill.visible = false


## Rest-pose frame of the skeleton: {U, F, scale}. {} when bones are missing.
func _frame() -> Dictionary:
	var hips: int = CharacterSkin._find_bone(_skel, "Hips")
	var head: int = CharacterSkin._find_bone(_skel, "Head")
	var foot: int = CharacterSkin._find_bone(_skel, "LeftFoot")
	var toe: int = CharacterSkin._find_bone(_skel, "LeftToeBase")
	if hips < 0 or head < 0 or foot < 0 or toe < 0:
		return {}
	var up: Vector3 = (_skel.get_bone_global_rest(head).origin - _skel.get_bone_global_rest(hips).origin).normalized()
	var fwd: Vector3 = _skel.get_bone_global_rest(toe).origin - _skel.get_bone_global_rest(foot).origin
	fwd = (fwd - up * fwd.dot(up)).normalized()
	if fwd.length_squared() < 0.5:
		return {}
	var sc: float = _skel.global_basis.get_scale().y
	return {"U": up, "F": fwd, "scale": maxf(sc, 0.0001)}


func _attach(bone_short: String, node_name: String) -> BoneAttachment3D:
	var idx: int = CharacterSkin._find_bone(_skel, bone_short)
	if idx < 0:
		return null
	var ba := BoneAttachment3D.new()
	ba.name = node_name
	_skel.add_child(ba)
	ba.bone_name = _skel.get_bone_name(idx)
	return ba


func _make_helmet(f: Dictionary) -> void:
	_helm_attach = _attach("Head", "MineHelmetAttach")
	if _helm_attach == null:
		return
	var model: Node3D = _load_model(HELMET_GLB)
	if model == null:
		model = _fallback_helmet()
	var u: Vector3 = f["U"]
	var fw: Vector3 = f["F"]
	var sk: float = f["scale"]
	var head: int = CharacterSkin._find_bone(_skel, "Head")
	var head_rest: Transform3D = _skel.get_bone_global_rest(head)
	var top_i: int = CharacterSkin._find_bone(_skel, "HeadTop_End")
	var crown: Vector3 = head_rest.origin + u * (0.12 / sk)
	if top_i >= 0:
		crown = _skel.get_bone_global_rest(top_i).origin
	# helmet model: +X (lamp side) -> F, +Y -> U
	var want := Basis(fw, u, fw.cross(u))
	var bounds: AABB = _model_bounds(model)
	var k: float = HELMET_LEN / maxf(bounds.size.x, 0.0001)
	var pivot := Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)   # bottom centre of the helmet
	var bone_rot: Basis = head_rest.basis.orthonormalized()
	var local_basis: Basis = bone_rot.inverse() * want
	var s_skel: float = k / sk
	var target_skel: Vector3 = crown - u * (HELMET_BELOW_CROWN / sk) - fw * (HELMET_BACK / sk)
	var target_local: Vector3 = head_rest.affine_inverse() * target_skel
	var bs: Basis = local_basis * Basis.from_scale(Vector3.ONE * s_skel)
	model.transform = Transform3D(bs, target_local - bs * pivot)
	_helm_attach.add_child(model)
	_helmet = model
	# lamp point: the node called Light_low if the model has it, else the front-top of the helmet
	_lamp_local = Vector3(bounds.end.x, bounds.get_center().y + bounds.size.y * 0.15, bounds.get_center().z)
	var lamp_node: Node = model.find_child("Light_low", true, false)
	if lamp_node is Node3D:
		var lt := Transform3D.IDENTITY   # transform of the lamp node relative to the model root
		var walk: Node = lamp_node
		while walk != null and walk != model:
			lt = (walk as Node3D).transform * lt
			walk = walk.get_parent()
		var lb: AABB = _model_bounds(lamp_node as Node3D, lt)
		if lb.size.length() > 0.0:
			_lamp_local = lb.get_center()


func _make_pick(f: Dictionary) -> void:
	_pick_attach = _attach("RightHand", "MinePickAttach")
	if _pick_attach == null:
		return
	var model: Node3D = _load_model(PICK_GLB)
	if model == null:
		model = _fallback_pick()
	var u: Vector3 = f["U"]
	var fw: Vector3 = f["F"]
	var sk: float = f["scale"]
	var hand: int = CharacterSkin._find_bone(_skel, "RightHand")
	var hand_rest: Transform3D = _skel.get_bone_global_rest(hand)
	var mid: int = CharacterSkin._find_bone(_skel, "RightHandMiddle1")
	var palm: Vector3 = hand_rest.origin
	if mid >= 0:
		palm = (hand_rest.origin + _skel.get_bone_global_rest(mid).origin) * 0.5
	var right: Vector3 = fw.cross(u)
	palm += (fw * PICK_SHIFT.x + u * PICK_SHIFT.y + right * PICK_SHIFT.z) / sk
	# pick model: +Y (handle -> head) -> F, +X (blade axis) -> U
	var want := Basis(u, fw, u.cross(fw)) * Basis(Vector3(0.0, 1.0, 0.0), deg_to_rad(PICK_ROLL_DEG))
	var bounds: AABB = _model_bounds(model)
	var k: float = PICK_LEN / maxf(bounds.size.y, 0.0001)
	var grip := Vector3(0.0, bounds.position.y + bounds.size.y * PICK_GRIP, 0.0)   # grip point on the handle axis (model space)
	var bone_rot: Basis = hand_rest.basis.orthonormalized()
	var bs: Basis = (bone_rot.inverse() * want) * Basis.from_scale(Vector3.ONE * (k / sk))
	var target_local: Vector3 = hand_rest.affine_inverse() * palm
	model.transform = Transform3D(bs, target_local - bs * grip)
	_pick_model = model
	_pick_bounds = bounds
	_pick_grip_pt = grip
	if _pick_flip:
		_flip_pick()
	_pick_attach.add_child(model)


# ───────────────────────────── lamp ─────────────────────────────

func _update_lamp() -> void:
	if _lamp == null or _fill == null:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		_lamp.visible = false
		_fill.visible = false
		return
	var pos: Vector3 = cam.global_position
	if _helmet != null and is_instance_valid(_helmet):
		var gb: Basis = _helmet.global_transform.basis
		if gb.get_scale().x > 0.0005:   # (first person scales the head to 0: then the camera is the lamp)
			pos = _helmet.global_transform * _lamp_local
	_lamp.global_transform = Transform3D(cam.global_transform.basis.orthonormalized(), pos)
	_fill.global_position = pos
	_lamp.visible = true
	_fill.visible = true


# ───────────────────────────── models ─────────────────────────────

func _load_model(path: String) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	var ps := load(path) as PackedScene
	if ps == null:
		return null
	var inst := ps.instantiate() as Node3D
	if inst == null:
		return null
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return inst


## Bounds of all meshes under `n` in the space of `n`'s parent (xf = the transform of `n` itself, identity for a root).
func _model_bounds(n: Node3D, xf: Transform3D = Transform3D.IDENTITY) -> AABB:
	var acc: Array = [AABB(), false]
	_bounds_rec(n, xf, acc, true)
	return acc[0]


func _bounds_rec(n: Node, xf: Transform3D, acc: Array, is_root: bool) -> void:
	var t: Transform3D = xf
	if not is_root and n is Node3D:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		var a: AABB = t * (n as MeshInstance3D).mesh.get_aabb()
		if bool(acc[1]):
			acc[0] = (acc[0] as AABB).merge(a)
		else:
			acc[0] = a
			acc[1] = true
	for c in n.get_children():
		_bounds_rec(c, t, acc, false)


## Used when the helmet file is missing: a yellow dome with a lamp lens on its +X side (model: +X front, +Y up, 0.30 m long).
func _fallback_helmet() -> Node3D:
	var root := Node3D.new()
	var dome := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.15
	sm.height = 0.22
	dome.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.95, 0.75, 0.1)
	m.roughness = 0.5
	dome.material_override = m
	dome.scale = Vector3(1.0, 1.0, 0.75)
	root.add_child(dome)
	var lens := MeshInstance3D.new()
	lens.name = "Light_low"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.03
	cm.bottom_radius = 0.03
	cm.height = 0.03
	lens.mesh = cm
	lens.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	lens.position = Vector3(0.15, 0.04, 0.0)
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(1.0, 0.95, 0.8)
	lm.emission_enabled = true
	lm.emission = Color(1.0, 0.95, 0.8)
	lens.material_override = lm
	root.add_child(lens)
	return root


## Used when the pickaxe file is missing: a wooden handle (along +Y) and a grey head across X, 1 m long.
func _fallback_pick() -> Node3D:
	var root := Node3D.new()
	var h := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.02
	cm.bottom_radius = 0.025
	cm.height = 0.9
	h.mesh = cm
	h.position = Vector3(0.0, 0.45, 0.0)
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.45, 0.3, 0.16)
	h.material_override = wm
	root.add_child(h)
	var head := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.7, 0.05, 0.05)
	head.mesh = bm
	head.position = Vector3(0.0, 0.9, 0.0)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.55, 0.57, 0.6)
	gm.metallic = 0.6
	gm.roughness = 0.4
	head.material_override = gm
	root.add_child(head)
	return root
