extends RefCounted
class_name FpsBotCombat
## القسم 9: قتال روبوت الـFPS. يشتغل لما الدماغ (FpsBotBrain) بحالة ENGAGE وعنده هدف ظاهر.
##   - مواجهة: يلتفت للهدف بوضع الاستهداف (أنميشن strafe) ويقترب/يبتعد لمدى مناسب.
##   - تحرك جانبي (strafe) باتجاه يتبدل عشوائياً، وقفزة أحياناً تحت النار.
##   - تغطية: لما يعبّي أو صحته تنزل يروح لنقطة ما يشوفه منها الهدف، ثم يرجع يطل.
##   - تعبئة: مخزن حقيقي لكل سلاح (احتياطي لا ينتهي)، وأنميشن التعبئة نفسه (puppet_sync).
##   - زمن رد فعل قبل أول طلقة، وتصويب بهامش خطأ (جاوسي) بنسبة من المسافة، يزيد لما يتحرك هو أو الهدف.
##   - رصاصة حقيقية (weapons/Bullet.gd) بصوت وفلاش ودخان مثل طلقات اللاعبين الآخرين؛ الضرر:
##       على اللاعب المحلي عبر Player.bullet_hit(amount, dir, zone)، وعلى روبوت عدو عبر FpsBot.take_hit.
## المستوى (bot.level): 0 سهل، 1 متوسط، 2 صعب (خطأ ~1% وزمن رد فعل قصير جداً).

const WC = preload("res://weapons/controller/WeaponController.gd")
const BulletScript = preload("res://weapons/Bullet.gd")
const BulletFxS = preload("res://weapons/BulletFx.gd")
const SfxS = preload("res://ui/WeaponSfx.gd")
const SenseS = preload("res://world/maps/FpsBotSense.gd")

const BULLET_SPEED: float = 210.0
const BULLET_RANGE: float = 140.0

## مخزن / فاصل الطلقات / زمن التعبئة / مضاعف الضرر (نفس أرقام WeaponController و WeaponDB).
const WEAPONS: Dictionary = {
	"m4": {"mag": 45, "interval": 0.09, "reload": 2.2, "mul": 1.0},
	"akm": {"mag": 30, "interval": 0.105, "reload": 2.3, "mul": 1.25},
	"uzi": {"mag": 32, "interval": 0.06, "reload": 1.7, "mul": 0.75},
	"pistol": {"mag": 15, "interval": 0.14, "reload": 1.5, "mul": 1.0},
}

## معاملات المستويات [سهل, متوسط, صعب]
const REACTION: Array[float] = [0.60, 0.32, 0.12]          # ثواني من ظهور الهدف لأول طلقة
const AIM_ERR: Array[float] = [0.0605, 0.033, 0.01]        # انحراف الطلقة كنسبة من المسافة (السهل والمتوسط +10% خطأ، الصعب ~1%)
const DMG_MUL: Array[float] = [0.6, 0.85, 1.0]
const BURST: Array[int] = [3, 5, 12]
const BURST_PAUSE: Array[float] = [0.55, 0.32, 0.10]
const HEAD_CHANCE: Array[float] = [0.05, 0.18, 0.40]
const MOVE_ERR: Array[float] = [2.0, 1.6, 1.15]            # مضاعف الخطأ وهو يتحرك بأقصى سرعة
const STRAFE_MIN: Array[float] = [1.4, 0.8, 0.35]
const STRAFE_MAX: Array[float] = [2.6, 1.8, 1.1]
const COVER_HP: Array[float] = [0.5, 0.4, 0.25]
const ALIGN_RAD: Array[float] = [0.10, 0.14, 0.22]         # أقصى انحراف بين نظر الجسم والهدف ليطلق
const TURN_MUL: Array[float] = [0.7, 1.0, 1.8]
const LEAD: Array[bool] = [false, true, true]

enum Mode { ATTACK, COVER }

var bot: Node3D = null
var weapon: String = "m4"
var mag: int = 45
var reloading: bool = false
var mode: Mode = Mode.ATTACK

var _lv: int = 1
var _target: Node = null
var _react_t: float = 0.0
var _fire_cd: float = 0.0
var _burst_left: int = 6
var _pause_t: float = 0.0
var _head_shot: bool = false
var _reload_t: float = 0.0
var _decide_t: float = 0.0
var _strafe_dir: float = 1.0
var _strafe_t: float = 1.0
var _cover_pos: Vector3 = Vector3.ZERO
var _cover_ok: bool = false
var _cover_t: float = 0.0
var _jump_t: float = 3.0


func _init(p_bot: Node3D) -> void:
	bot = p_bot
	set_level(int(p_bot.get("level")))
	set_weapon(weapon)


func set_level(level: int) -> void:
	_lv = clampi(level, 0, 2)
	_burst_left = BURST[_lv]
	var mv = bot.get("move")
	if mv != null:
		mv.turn_mul = TURN_MUL[_lv]


func set_weapon(id: String) -> void:
	if not WEAPONS.has(id):
		id = "m4"
	weapon = id
	mag = int(WEAPONS[id]["mag"])
	reloading = false
	_reload_t = 0.0
	bot.call("_set_reloading", false)


func reset() -> void:
	mag = int(WEAPONS[weapon]["mag"])
	reloading = false
	_reload_t = 0.0
	_target = null
	_react_t = 0.0
	_fire_cd = 0.0
	_pause_t = 0.0
	_cover_ok = false
	mode = Mode.ATTACK
	_burst_left = BURST[_lv]
	bot.call("_set_reloading", false)


# ------------------------------------------------------------------ دورة الإطار

func tick(delta: float) -> void:
	if bot == null or not bot.alive:
		return
	_fire_cd = maxf(0.0, _fire_cd - delta)
	_pause_t = maxf(0.0, _pause_t - delta)
	_jump_t -= delta
	_tick_reload(delta)

	var brain = bot.get("brain")
	var sense = bot.get("sense")
	var mv = bot.get("move")
	if brain == null or sense == null or mv == null:
		return

	if brain.state != FpsBotBrain.ENGAGE or brain.target == null or not is_instance_valid(brain.target):
		# مو بمواجهة: يعبّي لو المخزن ناقص (تعبئة تكتيكية)
		_target = null
		mode = Mode.ATTACK
		_cover_ok = false
		if not reloading and mag < int(int(WEAPONS[weapon]["mag"]) * 0.5):
			_start_reload()
		return

	var t: Node = brain.target
	if t != _target:
		_target = t
		_react_t = REACTION[_lv] * randf_range(0.8, 1.25)   # زمن رد الفعل عند أول ظهور / تغيير الهدف
		_burst_left = BURST[_lv]
		_head_shot = randf() < HEAD_CHANCE[_lv]
	var r: Dictionary = sense.rec_of(t)
	if r.is_empty():
		return
	var visible: bool = bool(r["in_view"]) and bool(r["spotted"])
	if visible:
		_react_t = maxf(0.0, _react_t - delta)

	# نقطة التصويب: الصدر، أو الرأس لو طلعت له نسبة الرأس وكان ظاهر
	var feet: Vector3 = (t as Node3D).global_position
	var aim: Vector3 = feet + Vector3.UP * 1.15
	var seen_aim: Vector3 = r["aim_pos"]
	if _head_shot and seen_aim.y - feet.y > 1.4:
		aim = feet + Vector3.UP * 1.58
	elif seen_aim.y - feet.y < 0.9:
		aim = seen_aim   # ما يشوف إلا رجله: يصوّب عليها
	if LEAD[_lv]:
		var d0: float = bot.eye().distance_to(aim)
		aim += (r["vel"] as Vector3) * (d0 / BULLET_SPEED + 0.05)

	var from: Vector3 = bot.eye()
	var yaw: float = atan2(-(aim.x - from.x), -(aim.z - from.z))
	var horiz: float = Vector2(aim.x - from.x, aim.z - from.z).length()
	mv.set_look(yaw, true)
	bot.set("pitch", clampf(atan2(aim.y - from.y, maxf(horiz, 0.01)), -1.2, 1.2))

	# تحرك / تغطية
	_decide_t -= delta
	if _decide_t <= 0.0:
		_decide_t = 0.12
		_decide_move(feet, float(r["dist"]), mv)

	# إطلاق
	if not visible or _react_t > 0.0 or reloading or mag <= 0 or _fire_cd > 0.0 or _pause_t > 0.0:
		return
	var diff: float = absf(angle_difference(float(bot.facing), yaw))
	if diff > ALIGN_RAD[_lv] or float(r["dist"]) > float(sense.view_range):
		return
	if not _clear_shot(aim, t):
		return   # a wall / object is between the bot and the target right now: never shoot through it
	_shoot(aim, feet, (r["vel"] as Vector3).length(), mv)


## true only when nothing of the world is between the bot's eye and the aim point (checked at the moment of the shot, so the
## 0.1 s old vision scan can never let a bullet go through a wall the target just stepped behind).
func _clear_shot(aim: Vector3, t: Node) -> bool:
	var space := bot.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(bot.eye(), aim, SenseS.MASK_WORLD)
	var ex: Array[RID] = []
	if t is CollisionObject3D:
		ex.append((t as CollisionObject3D).get_rid())
	var bb = bot.get("body")
	if bb is CollisionObject3D:
		ex.append((bb as CollisionObject3D).get_rid())
	q.exclude = ex
	return space.intersect_ray(q).is_empty()


# ------------------------------------------------------------------ الحركة القتالية

func _decide_move(target_feet: Vector3, dist: float, mv) -> void:
	var p: Vector3 = bot.global_position
	var to_t := Vector3(target_feet.x - p.x, 0.0, target_feet.z - p.z)
	var dir: Vector3 = to_t.normalized() if to_t.length() > 0.01 else Vector3.FORWARD
	var perp := Vector3(-dir.z, 0.0, dir.x)
	var hp_frac: float = float(bot.hp) / 100.0
	_cover_t = maxf(0.0, _cover_t - 0.12)

	# قرار التغطية: يعبّي أو صحته واطية
	var want_cover: bool = reloading or hp_frac < COVER_HP[_lv]
	if want_cover and mode == Mode.ATTACK and _cover_t <= 0.0:
		_cover_ok = _find_cover(target_feet, mv)
		if _cover_ok:
			mode = Mode.COVER
			_cover_t = 3.0 if reloading else 4.0
	if mode == Mode.COVER:
		if not _cover_ok or (not reloading and (_cover_t <= 0.0 or hp_frac >= COVER_HP[_lv])):
			mode = Mode.ATTACK
			_cover_t = 1.5   # ما يرجع للتغطية فوراً
		else:
			if p.distance_to(_cover_pos) > 0.8:
				mv.go_to(_cover_pos, &"sprint" if _lv == 2 else &"run")
			else:
				mv.stop()
			return

	# تحت النار: قفزة أحياناً (متوسط وصعب)
	if _lv >= 1 and _jump_t <= 0.0 and dist > 7.0 and mv.grounded and Time.get_ticks_msec() - int(bot.get("last_hit_msec")) < 1200:
		mv.jump()
		_jump_t = randf_range(2.0, 4.5) if _lv == 2 else randf_range(4.0, 8.0)

	var near: float = 5.0
	var far: float = 26.0 if _lv == 2 else 20.0
	if dist > far:
		mv.go_to(target_feet - dir * 14.0, &"sprint" if _lv == 2 else &"run")   # يتقدم
		return
	_strafe_t -= 0.12
	if _strafe_t <= 0.0:
		_strafe_dir = -_strafe_dir if randf() < 0.8 else _strafe_dir
		_strafe_t = randf_range(STRAFE_MIN[_lv], STRAFE_MAX[_lv])
	var back: float = 0.0
	if dist < near:
		back = -3.0          # قريب: يتراجع وهو يطلق
	elif dist > 15.0:
		back = 1.5           # يقرّب شوي
	var dest: Vector3 = p + perp * _strafe_dir * 2.6 + dir * back
	var mode_speed: StringName = &"walk" if _lv == 0 else (&"run" if _lv == 1 else &"run")
	mv.go_to(dest, mode_speed)


## نقطة قريبة ما يشوفها الهدف (شعاع من صدر الهدف لها يصطدم بالعالم). false لو ما لقى.
func _find_cover(target_feet: Vector3, mv) -> bool:
	var p: Vector3 = bot.global_position
	var space := bot.get_world_3d().direct_space_state
	var from: Vector3 = target_feet + Vector3.UP * 1.4
	var best: float = INF
	var found: bool = false
	for i in 14:
		var pt: Variant = mv.random_point_near(p, 3.0, 11.0)
		if pt == null:
			continue
		var c: Vector3 = pt
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, c + Vector3.UP * 1.0, 1))
		if hit.is_empty():
			continue                                  # الهدف يشوف النقطة
		var score: float = p.distance_to(c) + maxf(0.0, 8.0 - c.distance_to(target_feet)) * 2.0   # قريب منه = أسوأ
		if score < best:
			best = score
			_cover_pos = c
			found = true
	return found


# ------------------------------------------------------------------ تعبئة

func _start_reload() -> void:
	if reloading:
		return
	reloading = true
	_reload_t = float(WEAPONS[weapon]["reload"])
	bot.call("_set_reloading", true)


func _tick_reload(delta: float) -> void:
	if not reloading:
		return
	_reload_t -= delta
	if _reload_t <= 0.0:
		reloading = false
		mag = int(WEAPONS[weapon]["mag"])
		bot.call("_set_reloading", false)
		_burst_left = BURST[_lv]


# ------------------------------------------------------------------ إطلاق

func _shoot(aim: Vector3, target_feet: Vector3, target_speed: float, mv) -> void:
	var body = bot.get("body")
	if body == null:
		return
	var wc: Node = body.get_node_or_null("Weapons")
	var muzzle: Vector3 = bot.eye() + Vector3(-sin(float(bot.facing)), -0.2, -cos(float(bot.facing))) * 0.6
	if wc != null and wc.get("_ik") != null:
		muzzle = wc.call("_muzzle")
	# the gun must not poke through a wall: if the barrel is on the other side of something, the shot starts at the eye instead
	var mq := PhysicsRayQueryParameters3D.create(bot.eye(), muzzle, SenseS.MASK_WORLD)
	if not bot.get_world_3d().direct_space_state.intersect_ray(mq).is_empty():
		muzzle = bot.eye() + (aim - bot.eye()).normalized() * 0.15
	var dist: float = muzzle.distance_to(aim)

	# هامش الخطأ: نسبة من المسافة، يزيد مع حركته هو وحركة الهدف
	var own: float = clampf(mv.vel_h.length() / 2.9, 0.0, 1.0)
	var k: float = 1.0 + (MOVE_ERR[_lv] - 1.0) * own
	k *= 1.0 + (0.12 * target_speed if _lv < 2 else 0.04 * target_speed)
	var sigma: float = AIM_ERR[_lv] * dist * k
	var fwd: Vector3 = (aim - muzzle).normalized()
	var right: Vector3 = fwd.cross(Vector3.UP).normalized()
	var up2: Vector3 = right.cross(fwd).normalized()
	var off: Vector3 = right * randfn(0.0, sigma) + up2 * randfn(0.0, sigma)
	var dir: Vector3 = ((aim + off) - muzzle).normalized()

	var root: Node = bot.get_tree().current_scene
	var excl: RID = RID()
	var hb = body.get("_puppet_hitbox")
	if hb is CollisionObject3D:
		excl = (hb as CollisionObject3D).get_rid()
	var b: Node3D = BulletScript.new()
	b.call("setup", muzzle, dir, excl, BULLET_RANGE, BULLET_SPEED, _on_hit.bind(dir))
	root.add_child(b)
	var rid: int = int(bot.get_meta("room_id", 0))
	if rid < 0:   # مباراة الروم: اللاعبون الباقون يشوفون ويسمعون طلقة الروبوت
		var lan_n: Node = bot.get_tree().get_first_node_in_group("lan_net")
		if lan_n != null and lan_n.has_method("send_bot_shot"):
			lan_n.call("send_bot_shot", rid, muzzle, muzzle + dir * 60.0)
	if wc != null:
		wc.call("puppet_fire")      # فلاش + أنميشن الإطلاق + يسمعه باقي الروبوتات
	BulletFxS.muzzle_smoke(root, muzzle, dir)
	SfxS.play_remote_shot(bot, muzzle, weapon)
	SfxS.whiz(bot, muzzle, muzzle + dir * minf(dist, 60.0))

	var w: Dictionary = WEAPONS[weapon]
	_fire_cd = float(w["interval"])
	mag -= 1
	_burst_left -= 1
	if _burst_left <= 0:
		_burst_left = BURST[_lv]
		_pause_t = BURST_PAUSE[_lv] * randf_range(0.7, 1.3)
		_head_shot = randf() < HEAD_CHANCE[_lv]
	if mag <= 0:
		_start_reload()


## الرصاصة لمست شي. hit = نتيجة intersect_ray من Bullet.gd.
func _on_hit(hit: Dictionary, dir: Vector3) -> void:
	if bot == null or not is_instance_valid(bot):
		return
	var col = hit.get("collider")
	var pos: Vector3 = hit["position"]
	var root: Node = bot.get_tree().current_scene
	if col == null or not is_instance_valid(col):
		return
	var dmg_base: float = float(WEAPONS[weapon]["mul"]) * DMG_MUL[_lv]

	# روبوت (صندوق إصابة)
	var owner_bot = col.get("bot_owner") if col is Object else null
	if owner_bot != null and is_instance_valid(owner_bot):
		if String(owner_bot.get("team")) != String(bot.get("team")) and bool(owner_bot.get("alive")):
			var zone: String = col.zone_for_shape(int(hit["shape"]))
			owner_bot.call("take_hit", float(WC.ZONE_DAMAGE.get(zone, 25.0)) * dmg_base, zone, dir, bot)
			BulletFxS.blood(root, pos, dir)
		return   # زميل: الرصاصة تنمص فيه بدون ضرر

	# لاعب حقيقي بعيد (مباراة الروم): الضرر يُرسل له عبر الشبكة، وهو اللي يطبّقه على نفسه
	if col.has_method("peer_id") and col.has_method("zone_for_shape"):
		var pid: int = int(col.call("peer_id"))
		if pid > 0:
			var lan_h: Node = bot.get_tree().get_first_node_in_group("lan_net")
			if lan_h != null and lan_h.get("room_bots") != null:
				var pteam: String = String((lan_h.get("_teams") as Dictionary).get(pid, ""))
				if pteam != "" and pteam != String(bot.get("team")):
					var zr: String = col.call("zone_for_shape", int(hit["shape"]))
					lan_h.call("send_hit", pid, float(WC.ZONE_DAMAGE.get(zr, 25.0)) * dmg_base, zr, dir, "bot")
					BulletFxS.blood(root, pos, dir)
		return

	# اللاعب المحلي
	if col.has_method("bullet_hit") and not bool(col.get("is_puppet")):
		var lt: String = SenseS.local_team
		if lt != "" and lt == String(bot.get("team")):
			return   # زميل اللاعب
		var zn: String = _player_zone(col, pos)
		col.call("bullet_hit", float(WC.ZONE_DAMAGE.get(zn, 25.0)) * dmg_base, dir, zn)
		return

	# العالم
	BulletFxS.impact(root, pos, hit.get("normal", Vector3.UP), col)


## منطقة الإصابة على اللاعب المحلي من ارتفاع نقطة الإصابة (الكبسولة ما فيها صناديق إصابة).
func _player_zone(p: Node3D, pos: Vector3) -> String:
	var h: float = pos.y - p.global_position.y
	if bool(p.get("_is_crouched")):
		h *= 1.45
	if h >= 1.5:
		return "head"
	if h >= 1.05:
		return "chest"
	if h >= 0.8:
		return "abdomen"
	return "leg"
