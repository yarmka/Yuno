extends Node3D
class_name FpsBot
## روبوت ماب الـFPS (القسم 6: الشخصية). جسمه هو مشهد اللاعب نفسه (player/Player.tscn) بوضع الـpuppet، مثل أفاتارات اللاعبين الآخرين:
## نفس شجرة الأنميشن (مشي/جري/سترايف/وقوف)، نفس السقوط والـragdoll عند الموت، نفس السلاح بيده، ونفس صندوق الإصابة (HitBox).
## يأخذ سكن عشوائي من سكنات اللاعب (CharacterSkin.SKINS) ولون عشوائي.
## القسم 7 أضاف الحركة (FpsBotMove): go_to / stop_moving / set_look / clear_look / jump / wander. القرار والقتال يجون بعده؛ الجسم:
##   set_motion(world_velocity, facing_yaw, aiming, delta)   -> يحرك الأنميشن بنفس معادلات Player (gait / strafe)
##   take_hit(damage, zone, dir, shooter)                    -> الرصاص يستدعيها من WeaponController._resolve_shot
##   kill(dir) / revive_at(pos, yaw)
## الأرض: الجسم يتحرك بالإحداثيات (بدون capsule). snap_to_ground() يلصقه بالأرض بشعاع.

signal died(bot: Node, hit_dir: Vector3)
signal arrived                  # وصل للهدف (go_to)
signal stuck                    # تعلّق ولم يقدر يتفاداه

const PLAYER_SCENE = preload("res://player/Player.tscn")
const FpsTeams = preload("res://world/maps/FpsTeams.gd")
const PP = preload("res://ui/PlayerProfile.gd")
const MoveScript = preload("res://world/maps/FpsBotMove.gd")
const SenseScript = preload("res://world/maps/FpsBotSense.gd")
const BrainScript = preload("res://world/maps/FpsBotBrain.gd")
const CombatScript = preload("res://world/maps/FpsBotCombat.gd")

const NAMES: Array[String] = ["Zed", "Nova", "Rex", "Kira", "Vex", "Luna", "Jett", "Mira", "Blaze", "Ghost", "Raven", "Axel", "Sky", "Drift", "Echo", "Hawk"]
const MAX_HP: float = 100.0
const GROUND_RAY_UP: float = 1.2
const GROUND_RAY_DOWN: float = 3.0

var team: String = ""
var level: int = 1            # 0 سهل، 1 متوسط، 2 صعب (يستعملها قسم القتال)
var bot_name: String = "Bot"
var hp: float = MAX_HP
var alive: bool = true
## ===== أداء (لاق الجهاز): 7 شخصيات كاملة ثقيلة (~65 ألف مثلث لكل واحد + ظلال + أنميشن) =====
const PERF_EVERY: float = 0.25
const SHADOW_DIST: float = 24.0   # أبعد من كذا بدون ظل (الظل أغلى شي على الجوال)
var on_screen: bool = true        # هل ظاهر بكاميرا اللاعب (Move يوقف الأنميشن لو لا)
var _perf_t: float = 0.0
var _shadow_on: bool = true
var _anim_active: bool = true
var _guard_t: float = 0.0         # حارس الأرض: يمنع الروبوت يبقى تحت الأرض (متجمد أو بعد سقوط)
var _meshes: Array = []           # MeshInstance3D بالجسم (تتحدد مرة)
var _anim_trees: Array = []
var _modifiers: Array = []
var anim_snap: Array = []        # آخر مصفوفة أنميشن (puppet_snapshot): الهوست يرسلها للاعبين بمباراة الروم
var net_force_anim: bool = false  # مباراة الروم: الأنميشن شغّال دايماً (اللاعبون الباقون يشوفونه حتى لو الهوست ما يشوف الروبوت)
var frozen: bool = false      # مباراة الروبوتات: متجمد خارج مرحلة اللعب (لا يتحرك ولا يفكر ولا يطلق)
var facing: float = 0.0       # اتجاه النظر (نفس اتجاه كاميرا اللاعب)؛ جسم الـpuppet = facing + model_yaw_degrees
var pitch: float = 0.0
var aiming: bool = false      # true = وضع الاستهداف/القتال (أنميشن strafe + سلاح مرفوع)
var skin: StringName = &"ybot"
var body: CharacterPlayer = null
var last_attacker: Node = null

var _gait: float = 0.0
var _strafe_blend: Vector2 = Vector2(0.0, -1.0)
var _state: StringName = &"locomotion"
var _speed_smooth: float = 0.0
var _weapon: String = "m4"
var move: FpsBotMove = null
var sense: FpsBotSense = null     # القسم 8: الرؤية والسمع والذاكرة
var combat: FpsBotCombat = null   # القسم 9: مواجهة / تغطية / تعبئة / تصويب
var last_hit_msec: int = -100000
var reloading: bool = false
var brain: FpsBotBrain = null     # القسم 8: تجول / تحقيق / مطاردة / بحث / مواجهة
var _air_state: StringName = &""   # jump / run_jump / fall_loop / land أثناء الهواء (من FpsBotMove)
var _air_ts: float = 1.0


## يُنشئ الروبوت ويحطه في الماب. pos = موضع القدمين.
static func spawn(parent: Node, pos: Vector3, yaw: float, p_team: String, p_level: int) -> FpsBot:
	var b := FpsBot.new()
	b.team = p_team
	b.level = p_level
	parent.add_child(b)
	b.global_position = b.ground_point(pos)   # دايماً على الأرض الفعلية (مو على ارتفاع المربع)
	b.face(yaw)
	return b


## أرض صلبة تحت pos. أول شعاع قريب (من فوق الرأس)، ولو الروبوت أصلاً داخل الأرض/تحتها شعاع بعيد من فوق (مثل Player._ground_point).
## يرجّع pos نفسها لو ما لقى أرض.
func ground_point(pos: Vector3) -> Vector3:
	if not is_inside_tree():
		return pos
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 1.5, pos + Vector3.DOWN * 3.0, 1)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		q = PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 6.0, pos + Vector3.DOWN * 40.0, 1)
		hit = space.intersect_ray(q)
	if hit.is_empty():
		return pos
	return (hit["position"] as Vector3) + Vector3(0.0, 0.02, 0.0)


func _ready() -> void:
	name = "FpsBot"
	add_to_group("fps_bot")
	move = MoveScript.new(self)
	move.facing = facing
	move.arrived.connect(func() -> void: arrived.emit())
	move.stuck.connect(func() -> void: stuck.emit())
	sense = SenseScript.new(self)
	sense.apply_level(level)
	brain = BrainScript.new(self)
	combat = CombatScript.new(self)
	bot_name = NAMES[randi() % NAMES.size()]
	var ids: Array = CharacterSkin.SKINS.keys()
	skin = StringName(ids[randi() % ids.size()])   # سكن عشوائي من سكنات اللاعب
	body = PLAYER_SCENE.instantiate()
	body.is_puppet = true
	add_child(body)
	body.set_meta("pname", bot_name)
	body.set_meta("fps_bot", true)
	body.puppet_color = PP.COLORS[randi() % PP.COLORS.size()]   # لون عشوائي (يلوّن سكن ybot فقط)
	body.puppet_set_skin(skin)
	var hb = body.get("_puppet_hitbox")
	if hb != null:
		hb.set("bot_owner", self)
	var wc: Node = body.get_node_or_null("Weapons")
	if wc != null:
		wc.call("puppet_weapon", _weapon)
	_push_anim(0.0)
	face(facing)
	_meshes = body.find_children("*", "MeshInstance3D", true, false)
	_anim_trees = body.find_children("*", "AnimationTree", true, false)
	_modifiers = body.find_children("*", "SkeletonModifier3D", true, false)
	_perf_t = randf() * PERF_EVERY   # كل روبوت بفريم مختلف (ما تتجمع الكلفة)


## كل 0.25ث: يوقف الأنميشن والمعدّلات لو خارج الشاشة، ويطفي الظل لو بعيد. ما يلمس الميت (راغدول).
func _update_perf() -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	var feet: Vector3 = global_position
	var near: bool = cam.global_position.distance_to(feet) < 5.0
	on_screen = near or cam.is_position_in_frustum(feet + Vector3.UP * 0.9) or cam.is_position_in_frustum(feet + Vector3.UP * 1.7) or cam.is_position_in_frustum(feet + Vector3.UP * 0.1)
	if net_force_anim:
		on_screen = true
	_set_anim_active(on_screen)
	var shadow: bool = cam.global_position.distance_to(feet) < SHADOW_DIST
	if shadow != _shadow_on:
		_shadow_on = shadow
		var mode: int = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for m in _meshes:
			if is_instance_valid(m):
				(m as GeometryInstance3D).cast_shadow = mode


func _set_anim_active(on: bool) -> void:
	if on == _anim_active:
		return
	_anim_active = on
	for t in _anim_trees:
		if is_instance_valid(t):
			(t as AnimationTree).active = on
	for m in _modifiers:
		if is_instance_valid(m):
			(m as SkeletonModifier3D).active = on


func _physics_process(delta: float) -> void:
	if alive:
		_perf_t -= delta
		if _perf_t <= 0.0:
			_perf_t = PERF_EVERY
			_update_perf()
		_guard_t -= delta
		if _guard_t <= 0.0:
			_guard_t = 0.2
			_guard_floor()
	if alive and not frozen and move != null:
		if sense != null:
			sense.tick(delta)
		if brain != null:
			brain.tick(delta)
		if combat != null:
			combat.tick(delta)
		move.tick(delta)
	# القسم 1 (إصلاح الجري): puppet_apply يضع قيم المشي/الجري كـ"هدف" فقط، والجسم ينزلق لها بـ puppet_anim_tick كل إطار.
	# هذا الاستدعاء كان ينادى من LanNet للاعبين الحقيقيين فقط، فالروبوت يبقى على أول قيمة (وقوف) ويجري بدون أنميشن.
	if alive and body != null and _anim_active:
		body.puppet_anim_tick(delta)


## حارس الأرض (كل 0.2ث): الروبوت المتجمد (قبل الجولة / بعدها) ما يحرك نفسه، فلو انزرع تحت الأرض أو طفا ما أحد يصلحه.
## المتحرك يصلحه FpsBotMove، فهنا نتدخل فقط لو نزل تحت -1م (سقط خارج الأرض).
func _guard_floor() -> void:
	var p: Vector3 = global_position
	if frozen:
		var g: Vector3 = ground_point(p)
		if absf(g.y - p.y) > 0.08 and absf(g.y - p.y) < 8.0:
			global_position = Vector3(p.x, g.y, p.z)
			if body != null:
				body.position = Vector3.ZERO
	elif p.y < -1.0:
		var g2: Vector3 = ground_point(Vector3(p.x, 3.0, p.z))
		if g2.y > p.y:
			global_position = Vector3(p.x, g2.y, p.z)


## صوت (طلقة...) من FpsBotSense.report_noise: يوصل لكل الروبوتات الحيّة، وكل واحد يقرر هل يسمعه.
func hear_noise(pos: Vector3, kind: String, radius: float, source: Node) -> void:
	if alive and sense != null:
		sense.hear(pos, kind, radius, source)


## ===== واجهة الحركة (القسم 7) =====
## mode: &"walk" / &"run" / &"sprint"
func go_to(pos: Vector3, mode: StringName = &"run") -> void:
	if alive and move != null:
		move.go_to(pos, mode)


func stop_moving() -> void:
	if move != null:
		move.stop()


## ينظر باتجاه yaw (مثل كاميرا اللاعب). aim=true: وضع القتال (سترايف + سلاح مرفوع) والجسم يبقى موجّه للهدف وهو يتحرك.
func set_look(yaw: float, aim: bool = true) -> void:
	if move != null:
		move.set_look(yaw, aim)


func clear_look() -> void:
	if move != null:
		move.clear_look()


func jump() -> void:
	if move != null:
		move.jump()


func is_moving() -> bool:
	return move != null and move.is_moving()


func is_on_ground() -> bool:
	return move == null or move.grounded


## تجوّل عشوائي للتجربة (يمشي بين نقاط بالماب بدون أي ذكاء ثاني).
func set_wander(on: bool) -> void:
	if move != null:
		move.wander_enabled = on


## FpsBotMove يضبط حالة الهواء: kind = jump / run_jump / fall_loop / land، أو "" للرجوع للمشي.
func set_air_anim(kind: StringName, ts: float) -> void:
	_air_state = kind
	_air_ts = ts


## يغيّر سلاح الروبوت (m4 / akm / uzi / pistol) ويعبّي مخزنه.
func set_weapon(id: String) -> void:
	if combat != null:
		combat.set_weapon(id)
		_weapon = combat.weapon
	else:
		_weapon = id
	if body != null:
		var wc: Node = body.get_node_or_null("Weapons")
		if wc != null:
			wc.call("puppet_weapon", _weapon)


## FpsBotCombat يستدعيها: أنميشن التعبئة (puppet_sync).
func _set_reloading(on: bool) -> void:
	reloading = on


func is_alive() -> bool:
	return alive


## موضع القدمين (العالمي).
func feet() -> Vector3:
	return global_position


## موضع العين / الرأس (للرؤية والتصويب).
func eye() -> Vector3:
	return global_position + Vector3(0.0, 1.62, 0.0)


func chest() -> Vector3:
	return global_position + Vector3(0.0, 1.3, 0.0)


func face(yaw: float) -> void:
	facing = yaw
	if body != null:
		body.visual_root.global_rotation.y = yaw + deg_to_rad(body.model_yaw_degrees)   # نفس معادلة Player._face_yaw


## يلصق الجسم بالأرض (شعاع للأسفل على طبقة العالم 1). يرجّع true لو لقى أرض.
func snap_to_ground(rate: float = 0.0, delta: float = 0.0) -> bool:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * GROUND_RAY_UP, global_position + Vector3.DOWN * GROUND_RAY_DOWN, 1)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return false
	var gy: float = (hit["position"] as Vector3).y
	var p := global_position
	p.y = gy if rate <= 0.0 else move_toward(p.y, gy, rate * delta)
	global_position = p
	return true


## يحرك الأنميشن حسب سرعة الحركة الفعلية. يستدعيه قسم الحركة كل إطار.
## velocity = سرعة الأفقية بالعالم (م/ث). aim = وضع القتال (سترايف + سلاح مرفوع).
func set_motion(velocity: Vector3, yaw: float, aim: bool, delta: float) -> void:
	if not alive or body == null:
		return
	aiming = aim
	face(yaw)
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	var speed: float = hv.length()
	_speed_smooth = lerpf(_speed_smooth, speed, 1.0 - exp(-12.0 * delta))
	_gait = lerpf(_gait, float(body.call("_speed_to_gait", _speed_smooth)), 1.0 - exp(-12.0 * delta))
	if _gait < 0.03 and speed < 0.05:
		_gait = 0.0
	var local := Vector3.ZERO
	if speed > 0.05:
		# اتجاه الحركة بالنسبة لاتجاه الجسم (نفس Player: input_local = basis.inverse() * dir)
		local = Basis(Vector3.UP, yaw).inverse() * hv.normalized()
	var forward: float = -local.z
	var strafe: bool = aim and speed > 0.05 and forward < (0.93 if _state == &"strafe" else 0.85)
	if strafe:
		if _state != &"strafe":
			_strafe_blend = Vector2(local.x, local.z)
		_strafe_blend = _strafe_blend.lerp(Vector2(local.x, local.z), 1.0 - exp(-14.0 * delta))
		_state = &"strafe"
	else:
		_state = &"locomotion"
	_push_anim(speed)


## يرسل للجسم نفس مصفوفة puppet_snapshot اللي يستقبلها اللاعبون الآخرون (Player.puppet_apply).
func _push_anim(speed: float) -> void:
	if body == null or body.puppet_dead:
		return
	var ts_loc: float = float(body.call("_gait_time_scale", _gait))
	var ref: float = maxf(float(body.get("_strafe_ref_speed")), 0.01)
	var ts_str: float = speed / ref
	var st: String = String(_air_state) if _air_state != &"" else String(_state)
	var ts_cur: float = _air_ts if _air_state != &"" else 1.0
	var snap: Array = [st, _gait, _strafe_blend, ts_loc, ts_str, ts_cur, snappedf(pitch, 0.01), aiming, true, reloading, _weapon]
	anim_snap = snap
	body.puppet_apply(snap)


## رصاصة من لاعب (WeaponController._resolve_shot): الضرر محسوب حسب المنطقة والسلاح.
func take_hit(damage: float, zone: String, dir: Vector3, shooter: Node = null) -> void:
	if not alive:
		return
	last_attacker = shooter
	last_hit_msec = Time.get_ticks_msec()
	if sense != null:
		sense.alert(shooter)
	hp -= damage
	if hp <= 0.0:
		kill(dir)


func kill(dir: Vector3 = Vector3.ZERO) -> void:
	if not alive:
		return
	alive = false
	hp = 0.0
	if move != null:
		move.stop()
		move.vel_h = Vector3.ZERO
	_air_state = &""
	if body != null:
		body.puppet_die(dir)   # نفس موت اللاعب: ragdoll + صوت + ما أحد يقدر يصيبه
	died.emit(self, dir)


## يرجّع الروبوت حي بصحة كاملة في الموضع المحدد.
func revive_at(pos: Vector3, yaw: float) -> void:
	alive = true
	on_screen = true
	_set_anim_active(true)
	hp = MAX_HP
	pos = ground_point(pos)   # بعد الراغدول: دايماً على الأرض الفعلية
	global_position = pos
	_speed_smooth = 0.0
	_gait = 0.0
	_state = &"locomotion"
	_air_state = &""
	reloading = false
	if sense != null:
		sense.clear()
	if brain != null:
		brain.reset()
	if combat != null:
		combat.reset()
	if move != null:
		move.reset(pos, yaw)
	if body != null:
		body.position = Vector3.ZERO   # الراغدول ما يخلي الجسم منزاح تحت الأرض بعد الإحياء
		body.visual_root.position.y = body.model_y_offset
		body.puppet_revive()
	face(yaw)
	_push_anim(0.0)
