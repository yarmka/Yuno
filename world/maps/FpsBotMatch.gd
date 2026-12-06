extends Node
class_name FpsBotMatch
## القسم 10: مباراة الـFPS ضد الروبوتات (محلية بدون شبكة). تعمل كابن لـ LanNet وتستعمل نفس حالة الجولات (lan.fps) ونفس الإشارات،
## فالعدّاد والمشهد السينمائي والمشاهد وشاشة نهاية المباراة والجائزة تشتغل بدون أي تغيير.
##   فريقك (أحمر): أنت + 3 روبوتات زملاء  |  الخصم (أزرق): 4 روبوتات.  نفس نظام الجولات حتى LanNet.FPS_WIN_SCORE.
##   الروبوتات تُنشأ مرة عند بدء المباراة، وتُحيا في مربعات فريقها مع بداية كل جولة، وتتجمد خارج مرحلة اللعب.
## ids الروبوتات سالبة (-1..-7) عشان ما تتعارض مع ids اللاعبين.

const FpsTeams = preload("res://world/maps/FpsTeams.gd")
const SenseS = preload("res://world/maps/FpsBotSense.gd")
const SpawnPoints = preload("res://world/SpawnPoints.gd")
const GridS = preload("res://world/maps/FpsBotGrid.gd")
const GRID_BUDGET_US: int = 2500   # ميزانية بناء شبكة المسارات كل فريم (2.5 مللي: بدون لاق على الجوال)

var lan: Node = null
var level: int = 1
var bots: Dictionary = {}      # id (سالب) -> FpsBot
## الضغط: لو الجولة طوّلت، الروبوتات الحيّة اللي ما تقاتل تعرف مكان أقرب عدو فتتجه له (بدونها الروبوتات ممكن تتجول ولا تلتقي أبداً).
const PUSH_AFTER: Array[float] = [40.0, 28.0, 18.0]   # ثواني من بداية الجولة [سهل, متوسط, صعب]
const PUSH_EVERY: float = 7.0

var room_mode: bool = false   # مباراة الروم: LanNet يدير الجولات، وهذا المدير يشغّل الروبوتات فقط (الهوست)
var _gap: float = 0.0
var _play_t: float = 0.0
var _push_cd: float = 0.0
var _wait: float = 0.0
## الروبوتات ما تبدأ قبل اللاعب: المباراة المحلية تنتظر لين تخلص سينمائية دخول الماب (MainMenu يستدعي release عبر LanNet.fps_intro_done).
var _hold: bool = true
var _hold_t: float = 0.0      # مدة الانتظار؛ صمام أمان لو ما وصل release من السينمائية
var _hold_idle: float = 0.0   # مدة ما فيه سينمائية شغالة وأنا لسا ممسوك
const HOLD_MAX: float = 40.0
const GO_DELAY: float = 1.5   # وقفة صغيرة بعد ما تخلص السينمائية قبل ما تتحرك الروبوتات


## يبدأ المباراة: ينشئ الروبوتات ويضع الجولة بوضع الانتظار (الروبوتات متجمدة في مربعاتها).
func start(p_lan: Node, p_level: int, p_mine: int = 4, p_enemy: int = 4) -> bool:
	lan = p_lan
	level = clampi(p_level, 0, 2)
	var map: Node = _map_root()
	if map == null:
		push_warning("FpsBotMatch: no spawn points on the map.")
		return false
	SenseS.local_team = FpsTeams.RED
	GridS.current = GridS.new()   # شبكة مسارات للروبوتات (تنبني على دفعات بـ _process؛ لين تجهز يمشون بالأشعة)
	var teams: Dictionary = lan.get("_teams")
	teams[1] = FpsTeams.RED
	var next_id: int = -1
	var mine: int = clampi(p_mine, 1, FpsTeams.TEAM_SIZE)
	var enemy: int = clampi(p_enemy, 1, FpsTeams.TEAM_SIZE)
	for i in mine - 1:   # زملائي (مربعي هو 0)
		_add_bot(map, FpsTeams.RED, i + 1, next_id, teams)
		next_id -= 1
	for i in enemy:
		_add_bot(map, FpsTeams.BLUE, i, next_id, teams)
		next_id -= 1
	lan.set("fps", {"on": true, "red": 0, "blue": 0, "round": 0, "phase": "waiting", "winner": ""})
	_hold = true
	_wait = float(lan.get("FPS_START_DELAY"))
	_notify()
	return true


## اللاعب خلّص السينمائية وصار جاهز: تبدأ الجولة الأولى بعد وقفة قصيرة.
func release() -> void:
	if not _hold:
		return
	_hold = false
	_wait = maxf(_wait, 0.0) + GO_DELAY


## مباراة الروم (الهوست فقط): يكمّل كل فريق بالروبوتات لين يوصل fill_to (2..4). ids الروبوتات سالبة، ومربعاتها من الآخر (3، 2...)
## عشان ما تتعارض مع مربعات اللاعبين (0، 1...).
func start_room(p_lan: Node, p_level: int, fill_to: int) -> bool:
	lan = p_lan
	level = clampi(p_level, 0, 2)
	room_mode = true
	var map: Node = _map_root()
	if map == null:
		return false
	SenseS.local_team = String(lan.call("my_team"))
	GridS.current = GridS.new()
	var teams: Dictionary = lan.get("_teams")
	var humans: Dictionary = {FpsTeams.RED: 0, FpsTeams.BLUE: 0}
	for pid in teams:
		var t: String = String(teams[pid])
		if humans.has(t):
			humans[t] = int(humans[t]) + 1
	var next_id: int = -1
	for team in [FpsTeams.RED, FpsTeams.BLUE]:
		var need: int = clampi(fill_to - int(humans[team]), 0, FpsTeams.TEAM_SIZE - int(humans[team]))
		for i in need:
			_add_bot(map, team, FpsTeams.TEAM_SIZE - 1 - i, next_id, {})
			next_id -= 1
	return true


## LanNet يستدعيها عند كل تغيّر مرحلة (الهوست): يرجّع الروبوتات/يجمّدها/يطلقها حسب المرحلة.
func on_phase(ph: String) -> void:
	match ph:
		"waiting":
			_revive_all()
		"playing":
			_freeze_all(false)
			_play_t = 0.0
			_push_cd = 0.0
		"ended", "over":
			_freeze_all(true)


func bot_alive_count(team: String) -> int:
	var n: int = 0
	for id in bots:
		var b: FpsBot = bot_of(int(id))
		if b != null and b.alive and b.team == team:
			n += 1
	return n


func bot_total(team: String) -> int:
	var n: int = 0
	for id in bots:
		var b: FpsBot = bot_of(int(id))
		if b != null and b.team == team:
			n += 1
	return n


func team_of(id: int) -> String:
	var b: FpsBot = bot_of(id)
	return String(b.team) if b != null else ""


## لقطة الروبوتات للشبكة: [id, فريق, موضع, اتجاه الجسم, مصفوفة الأنميشن, ميت؟, سكن, اسم, سرعة].
func net_snapshot() -> Array:
	var out: Array = []
	for id in bots:
		var b: FpsBot = bot_of(int(id))
		if b == null or b.body == null:
			continue
		var vis = b.body.get("visual_root")
		var yaw: float = (vis as Node3D).global_rotation.y if vis != null else 0.0
		out.append([int(id), String(b.team), b.global_position, yaw, b.anim_snap, not b.alive, String(b.skin), String(b.bot_name), b.move.vel_h if b.move != null else Vector3.ZERO])
	return out


func _map_root() -> Node:
	for n in get_tree().get_nodes_in_group("spawn_point"):
		if n is Node3D and (n as Node).is_inside_tree() and not ((n as Node).get_viewport() is SubViewport):
			var holder: Node = (n as Node).get_parent()   # SpawnPoints
			return holder.get_parent() if holder != null and holder.get_parent() != null else holder
	return null


func _add_bot(map: Node, team: String, slot: int, id: int, teams: Dictionary) -> void:
	var sp: Dictionary = SpawnPoints.pick_team(get_tree(), team, slot)
	var pos: Vector3 = sp.get("pos", Vector3.ZERO)
	var yaw: float = float(sp.get("yaw", 0.0))
	var b: FpsBot = FpsBot.spawn(map, pos, yaw, team, level)
	b.frozen = true
	b.set_meta("slot", slot)
	b.set_meta("room_id", id)
	b.net_force_anim = room_mode
	bots[id] = b
	teams[id] = team


func bot_of(id: int) -> FpsBot:
	var b = bots.get(id)
	return b if b != null and is_instance_valid(b) else null


## ids الروبوتات الأحياء (للمشاهد).
func alive_ids() -> Array:
	var out: Array = []
	for id in bots:
		var b: FpsBot = bot_of(int(id))
		if b != null and b.alive:
			out.append(int(id))
	return out


func _process(delta: float) -> void:
	delta = minf(delta, 0.1)   # أول فريم بعد تحميل ثقيل ما يقفز بالمؤقتات
	var grid = GridS.current
	if grid != null and not bool(grid.ready) and not bots.is_empty():
		var any_bot: FpsBot = bot_of(int(bots.keys()[0]))
		if any_bot != null:
			grid.step(any_bot.get_world_3d().direct_space_state, GRID_BUDGET_US)
	if lan == null or not is_instance_valid(lan):
		return
	var fps: Dictionary = lan.get("fps")
	if not bool(fps.get("on", false)):
		return
	if room_mode:   # الجولات يديرها LanNet؛ هنا بس الدفع (لو الجولة طوّلت الروبوتات تروح لأقرب عدو)
		if String(fps.get("phase", "")) == "playing":
			_play_t += delta
			if _play_t >= PUSH_AFTER[level]:
				_push_cd -= delta
				if _push_cd <= 0.0:
					_push_cd = PUSH_EVERY
					_push()
		return
	match String(fps.get("phase", "")):
		"waiting":
			if _hold:   # اللاعب لسا في السينمائية: الروبوتات متجمدة
				_hold_t += delta
				var pl0: Node = get_tree().get_first_node_in_group("player")
				var in_intro: bool = pl0 != null and pl0.has_method("is_intro_active") and bool(pl0.call("is_intro_active"))
				_hold_idle = 0.0 if in_intro else _hold_idle + delta
				# صمام أمان: السينمائية خلصت/انقطعت (أو ما بدأت) ولا وصل release؛ لا تبقى الروبوتات متجمدة للأبد
				if _hold_idle >= 1.0 or _hold_t >= HOLD_MAX:
					release()
				return
			if _wait > 0.0:
				_wait -= delta
				return
			if _alive_count(FpsTeams.RED) > 0 and _alive_count(FpsTeams.BLUE) > 0:
				fps["round"] = int(fps.get("round", 0)) + 1
				fps["phase"] = "playing"
				fps["winner"] = ""
				_freeze_all(false)
				_play_t = 0.0
				_push_cd = 0.0
				_notify()
		"playing":
			var ar: int = _alive_count(FpsTeams.RED)
			var ab: int = _alive_count(FpsTeams.BLUE)
			if ar > 0 and ab > 0:
				_play_t += delta
				if _play_t >= PUSH_AFTER[level]:
					_push_cd -= delta
					if _push_cd <= 0.0:
						_push_cd = PUSH_EVERY
						_push()
				return
			var winner: String = ""
			if ar == 0 and ab > 0:
				winner = FpsTeams.BLUE
			elif ab == 0 and ar > 0:
				winner = FpsTeams.RED
			if winner != "":
				fps[winner] = int(fps.get(winner, 0)) + 1
			fps["winner"] = winner
			var is_over: bool = winner != "" and int(fps[winner]) >= int(lan.get("FPS_WIN_SCORE"))
			fps["phase"] = "over" if is_over else "ended"
			_gap = float(lan.get("FPS_OVER_GAP")) if is_over else float(lan.get("FPS_ROUND_GAP"))
			_freeze_all(true)
			_notify()
			lan.emit_signal("fps_round_ended", winner)
		"ended":
			_gap -= delta
			if _gap <= 0.0:
				_revive_all()   # كل الروبوتات (أحياء وأموات) ترجع حية في مربعاتها
				_wait = float(lan.get("FPS_START_DELAY"))
				fps["phase"] = "waiting"
				_notify()
		"over":
			_gap -= delta
			if _gap <= 0.0:
				_finish()


## كل روبوت حي (ما هو بمواجهة) يتجه لأقرب عدو حي.
func _push() -> void:
	var pl: Node = get_tree().get_first_node_in_group("player")
	var player_alive: bool = pl is Node3D and not (pl.has_method("is_dead") and bool(pl.call("is_dead")))
	for id in bots:
		var b: FpsBot = bot_of(int(id))
		if b == null or not b.alive or b.brain == null or b.brain.state == FpsBotBrain.ENGAGE:
			continue
		var best: Node = null
		var best_d: float = INF
		for id2 in bots:
			var e: FpsBot = bot_of(int(id2))
			if e == null or not e.alive or e.team == b.team:
				continue
			var d: float = b.global_position.distance_squared_to(e.global_position)
			if d < best_d:
				best_d = d
				best = e
		if b.team != SenseS.local_team and player_alive:
			var dp: float = b.global_position.distance_squared_to((pl as Node3D).global_position)
			if dp < best_d:
				best_d = dp
				best = pl
		if room_mode:   # لاعبون حقيقيون بعيدون بالفريق الثاني
			var avs: Dictionary = lan.get("_avatars")
			var tms: Dictionary = lan.get("_teams")
			for pid in avs:
				var av = avs[pid]
				if int(pid) <= 0 or av == null or not is_instance_valid(av) or not (av is Node3D) or bool(av.get("puppet_dead")):
					continue
				if not tms.has(pid) or String(tms[pid]) == b.team:
					continue
				var da: float = b.global_position.distance_squared_to((av as Node3D).global_position)
				if da < best_d:
					best_d = da
					best = av
		if best != null and b.sense != null:
			b.sense.alert(best)


## أحياء الفريق: الروبوتات الحية + أنا (إذا فريقي وأنا حي).
func _alive_count(team: String) -> int:
	var n: int = 0
	for id in bots:
		var b: FpsBot = bot_of(int(id))
		if b != null and b.alive and b.team == team:
			n += 1
	if team == FpsTeams.RED:
		var pl: Node = get_tree().get_first_node_in_group("player")
		if pl != null and not (pl.has_method("is_dead") and bool(pl.call("is_dead"))):
			n += 1
	return n


func _freeze_all(on: bool) -> void:
	for id in bots:
		var b: FpsBot = bot_of(int(id))
		if b == null:
			continue
		b.frozen = on
		if on and b.alive:
			b.stop_moving()


func _revive_all() -> void:
	var red_slot: int = 1
	var blue_slot: int = 0
	for id in bots:
		var b: FpsBot = bot_of(int(id))
		if b == null:
			continue
		var slot: int = int(b.get_meta("slot", -1))
		if slot < 0:
			if b.team == FpsTeams.RED:
				slot = red_slot
				red_slot += 1
			else:
				slot = blue_slot
				blue_slot += 1
		var sp: Dictionary = SpawnPoints.pick_team(get_tree(), b.team, slot)
		if not sp.is_empty():
			b.revive_at(sp["pos"] as Vector3, float(sp["yaw"]))
		b.frozen = true


func _notify() -> void:
	lan.emit_signal("fps_changed")
	lan.call("_fps_phase_hook")


## نهاية المباراة: يطفي الحالة، يرجع MainMenu لاختيار الفريق (fps_back_to_select)، وينظف الروبوتات.
func _finish() -> void:
	lan.set("fps", {"on": false, "red": 0, "blue": 0, "round": 0, "phase": "off", "winner": ""})
	_notify()
	lan.call("_fps_back_local")
	stop()


## يحذف الروبوتات والمدير (نهاية المباراة أو الخروج للقائمة).
func stop() -> void:
	SenseS.local_team = ""
	GridS.current = null
	var teams = lan.get("_teams") if lan != null and is_instance_valid(lan) else null
	for id in bots:
		if teams != null:
			(teams as Dictionary).erase(id)
		var b: FpsBot = bot_of(int(id))
		if b != null:
			b.queue_free()
	bots.clear()
	if teams != null and not room_mode:
		(teams as Dictionary).erase(1)
	if lan != null and is_instance_valid(lan):
		if lan.get("bot_match") == self:
			lan.set("bot_match", null)
		if lan.get("room_bots") == self:
			lan.set("room_bots", null)
	queue_free()
