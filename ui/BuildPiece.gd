extends StaticBody3D
## A built piece with health (section 7). Made by ui/BuildPieces.gd (make / spawn) - the numbers (hp per material, how much a
## bullet / a blast hurts it) come from the tables there; this script only keeps the state and reacts to damage.
##
##  * Bullets  -> WeaponController._resolve_shot calls bullet_hit_at(pos, damage) (same hook the helicopter uses), so bullets and
##                blasts can be told apart: damage x bullet_mul.
##  * RPG      -> ExplosionFx._world calls take_damage(amount) on everything near the blast: damage x blast_mul.
##                (ExplosionFx also reads `block_size` to measure the distance to the SURFACE, not to the bottom-centre origin.)
##  * Cracks   -> below 66 % and 33 % hp the piece swaps to a darker, cracked material (cached, shared by all pieces).
##  * Break    -> at 0 hp: debris burst + sound, the piece leaves the "built_piece" group and is freed (no refund).
## Multiplayer: every damage change is sent to LanNet (send_build_hp, absolute hp); a change that comes from another device arrives in
## net_set_hp() (it never goes back to the network, and hp only ever goes down). Place / demolish / upgrade are sent by the placer / the tool.

const GameSfx = preload("res://audio/GameSfx.gd")

signal broken(piece: Node3D)

const STAGE_LIMITS := [0.66, 0.33]    # hp share below which stage 1 / stage 2 (cracked) starts
const MAX_DEBRIS := 22
## One hit never counts for more than this (before the material multiplier). The helicopter gun sends 5000 / 9999 ("destroy any block"),
## which would one-shot even a steel tower: capped, a steel wall still needs a few helicopter rounds.
const MAX_HIT := 300.0

var cat: String = ""
var mat: String = ""
var max_hp: float = 100.0
var hp: float = 100.0
var bullet_mul: float = 1.0
var blast_mul: float = 1.0
var block_size: Vector3 = Vector3.ONE   # read by ExplosionFx._world
var debris_color: Color = Color(0.6, 0.6, 0.6)
var break_sound: String = "impact_hard"

var _stage_mats: Array = []             # [intact, cracked, badly cracked] (StandardMaterial3D, shared)
var _stage: int = 0
var _dead: bool = false


## Called by BuildPieces.make() and again when the piece is upgraded (new material = full health).
func setup(p_cat: String, p_mat: String, p_hp: float, p_bullet_mul: float, p_blast_mul: float, p_size: Vector3, p_mats: Array, p_color: Color, p_sound: String) -> void:
	cat = p_cat
	mat = p_mat
	max_hp = maxf(p_hp, 1.0)
	hp = max_hp
	bullet_mul = p_bullet_mul
	blast_mul = p_blast_mul
	block_size = p_size
	_stage_mats = p_mats
	debris_color = p_color
	break_sound = p_sound
	_stage = 0
	_apply_stage()
	_mark_dirty()   # (an upgrade: the save file must know; does nothing while the piece is not in the tree yet)


## Loading a saved piece: keep its damage.
func set_hp(value: float) -> void:
	hp = clampf(value, 1.0, max_hp)
	_update_stage()


func health_ratio() -> float:
	return hp / max_hp


func is_broken() -> bool:
	return _dead


func bullet_hit_at(pos: Vector3, dmg: float) -> void:
	_hurt(minf(dmg, MAX_HIT) * bullet_mul, pos, false)


func take_damage(amount: float) -> void:
	_hurt(minf(amount, MAX_HIT) * blast_mul, global_position + Vector3(0.0, block_size.y * 0.5, 0.0), true)


func _hurt(amount: float, at: Vector3, blast: bool) -> void:
	if _dead or amount <= 0.0:
		return
	hp -= amount
	_mark_dirty()
	_net_hp()
	if hp <= 0.0:
		_break(at, blast)
		return
	_update_stage()


## Damage that happened on another device (LanNet._b_hp): same result here, nothing is sent back.
func net_set_hp(value: float) -> void:
	if _dead or value >= hp:
		return
	hp = value
	if hp <= 0.0:
		_break(global_position + Vector3(0.0, block_size.y * 0.5, 0.0), true)
		return
	_update_stage()


func _net_hp() -> void:
	if not is_inside_tree():
		return
	var lan := get_tree().get_first_node_in_group("lan_net")
	if lan != null and lan.has_method("send_build_hp"):
		lan.call("send_build_hp", self)


func _update_stage() -> void:
	var r := hp / max_hp
	var s := 0
	if r <= float(STAGE_LIMITS[1]):
		s = 2
	elif r <= float(STAGE_LIMITS[0]):
		s = 1
	if s != _stage:
		_stage = s
		_apply_stage()


func _apply_stage() -> void:
	if _stage_mats.is_empty():
		return
	var m = _stage_mats[mini(_stage, _stage_mats.size() - 1)]
	for ch in get_children():
		if ch is MeshInstance3D:
			(ch as MeshInstance3D).material_override = m


func _mark_dirty() -> void:
	if is_inside_tree():
		get_tree().call_group("build_save", "mark_dirty")


func _exit_tree() -> void:
	_mark_dirty()


func save_record() -> Dictionary:
	var b := global_basis
	return {
		"c": cat,
		"m": mat,
		"p": [snappedf(global_position.x, 0.001), snappedf(global_position.y, 0.001), snappedf(global_position.z, 0.001)],
		"r": snappedf(atan2(-b.x.z, b.x.x), 0.0001),
		"h": snappedf(hp, 0.1),
		"$": int(get_meta("price", 0)),
	}


func _break(at: Vector3, blast: bool) -> void:
	if _dead:
		return
	_dead = true
	remove_from_group("built_piece")   # nobody (snapping, demolish tool, save) sees it any more
	var root := get_tree().current_scene
	if root != null:
		_debris(root, global_position + Vector3(0.0, block_size.y * 0.5, 0.0), blast)
		GameSfx.play_at(root, break_sound, at, 3.0 if blast else 0.0, randf_range(0.65, 0.8))
	broken.emit(self)
	queue_free()


## One short burst of small chunks in the colour of the material (CPU particles, freed by themselves).
func _debris(root: Node, center: Vector3, strong: bool) -> void:
	var p := CPUParticles3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 0.16
	var m := StandardMaterial3D.new()
	m.albedo_color = debris_color
	m.roughness = 0.9
	bm.material = m
	p.mesh = bm
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = clampi(int(block_size.length() * 3.0) + 8, 10, MAX_DEBRIS)
	p.lifetime = 1.6
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 9.0 if strong else 5.0
	p.gravity = Vector3(0.0, -12.0, 0.0)
	p.angular_velocity_min = -360.0
	p.angular_velocity_max = 360.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.8
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.emitting = true
	root.add_child(p)
	p.global_position = center
	root.get_tree().create_timer(p.lifetime + 0.5).timeout.connect(p.queue_free)
