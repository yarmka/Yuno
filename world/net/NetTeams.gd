extends "res://world/net/NetRooms.gd"


# ───────────── Auth (الخادم يتحقق من كلمة المرور) ─────────────

@rpc("any_peer", "reliable")
func _hello(pw: String, pname: String, proto: int = 0) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if proto != NET_PROTOCOL:   # a different build of the game: its packets would not match ours
		_denied.rpc_id(id, "نسخة اللعبة عندك مختلفة عن نسخة المضيف، حدّث اللعبة وجرّب مرة ثانية")
		await get_tree().create_timer(0.3).timeout
		if multiplayer.multiplayer_peer != null:
			multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	if _password != "" and pw != _password:
		_denied.rpc_id(id, "كلمة المرور غير صحيحة")
		await get_tree().create_timer(0.3).timeout
		if multiplayer.multiplayer_peer != null:
			multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	if multiplayer.get_peers().size() + 1 > int(_room.get("max", 10)):
		_denied.rpc_id(id, "الروم ممتلئ")
		return
	_authed[id] = true
	var clean := pname.strip_edges().substr(0, 20)
	if clean.is_empty():
		clean = "Player"
	_names[id] = clean
	_accepted.rpc_id(id, str(_room.get("map", "")))
	var nm := get_tree().get_first_node_in_group("npc_manager")
	if nm != null:
		nm.call("net_dirty")   # the newcomer gets the citizens at once
	_roster.rpc_id(id, _names)
	_team_state.rpc_id(id, _teams, _rdy)   # اللاعب الجديد يشوف مين في أي فريق ومين مستعد
	_fps_state.rpc_id(id, fps)             # والنتيجة الحالية
	_world_set.rpc_id(id, _world_state())
	_world_resend[id] = 3
	_kick_resync()
	if not _dmg_acc.is_empty():
		_sync_damage.rpc_id(id, _dmg_acc)
	if not _build_db.is_empty():
		_b_snapshot.rpc_id(id, _build_db)   # every piece built so far (with its damage)
	if has_method("send_cardmg_snapshot"):
		call("send_cardmg_snapshot", id)   # damaged cars (parts, tyres, windows, fire)
	var vsnap: Dictionary = _vein_snapshot_data()
	if not vsnap.is_empty():
		_vein_snapshot.rpc_id(id, vsnap)    # damaged / broken ore veins
	for pid in _authed:
		if pid != id:
			_announce.rpc_id(pid, id, clean, true, _names.size())
	_show_announce(clean, true, _names.size())


@rpc("authority", "reliable")
func _denied(reason: String) -> void:
	leave()
	join_failed.emit(reason)


@rpc("authority", "reliable")
func _accepted(map_path: String) -> void:
	in_room = true
	_kick_resync()
	joined.emit(map_path)


@rpc("authority", "reliable")
func _roster(names: Dictionary) -> void:
	_names = names


## الخادم يعلن دخول/خروج لاعب لكل الباقين (يظهر كبطاقة جميلة في الشات).
@rpc("authority", "reliable")
func _announce(id: int, pname: String, joined: bool, count: int) -> void:
	if joined:
		_kick_resync()   # a new player: everybody re-sends their state + parked cars, so he sees the whole world at once
		_names[id] = pname
	else:
		_names.erase(id)
	_show_announce(pname, joined, count)


func _show_announce(pname: String, joined: bool, count: int) -> void:
	var chat := get_tree().get_first_node_in_group("chat_system")
	if chat != null and chat.has_method("announce_player"):
		chat.call("announce_player", pname, joined, count)


# ───────────── فرق ماب الـFPS (الهوست هو المرجع) ─────────────

## اختيار فريق ("red" / "blue")، أو "" للخروج من الفريق (يرجع يختار). النتيجة تجي في الإشارة team_result.
func request_team(team: String) -> void:
	if not in_room or multiplayer.multiplayer_peer == null:
		team_result.emit(team, false)
		return
	if multiplayer.is_server():
		_team_set(1, team)
	else:
		_team_req.rpc_id(1, team)


## قائمتا الفريقين: {"red": [{"name", "me"}], "blue": [...]} (الجاهزة لـ TeamSelect.set_roster)
func team_rosters() -> Dictionary:
	var me: int = multiplayer.get_unique_id() if multiplayer.multiplayer_peer != null else 1
	var red: Array = []
	var blue: Array = []
	for pid in _teams:
		var e := {"name": String(_names.get(pid, "Player")), "me": int(pid) == me, "ready": bool(_rdy.get(pid, false))}
		if String(_teams[pid]) == FpsTeams.RED:
			red.append(e)
		elif String(_teams[pid]) == FpsTeams.BLUE:
			blue.append(e)
	return {"red": red, "blue": blue}


## فريقي الحالي ("red" / "blue" / "" لو ما اخترت).
func my_team() -> String:
	var me: int = multiplayer.get_unique_id() if multiplayer.multiplayer_peer != null else 1
	return String(_teams.get(me, ""))


func _team_count(team: String, except_id: int) -> int:
	var n: int = 0
	for pid in _teams:
		if int(pid) != except_id and String(_teams[pid]) == team:
			n += 1
	return n


@rpc("any_peer", "reliable")
func _team_req(team: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not _authed.has(id):
		return
	_team_set(id, team)


## على الهوست فقط: يتحقق (الفريق صحيح وفيه مكان) ثم يطبّق ويبث القائمة للكل ويرد على صاحب الطلب.
func _team_set(id: int, team: String) -> void:
	var ok: bool = true
	if team != "" and team != FpsTeams.RED and team != FpsTeams.BLUE:
		ok = false
	elif team != "" and _team_count(team, id) >= FpsTeams.TEAM_SIZE:
		ok = false
	if ok:
		if team == "":
			_teams.erase(id)
		else:
			_teams[id] = team
		_rdy.erase(id)   # تغيير الفريق يلغي الاستعداد
		_broadcast_teams()
	if id == 1:
		team_result.emit(team, ok)
	else:
		_team_res.rpc_id(id, team, ok)


## الهوست: يبث الفرق + الاستعداد لكل المتصلين ويحدّث نفسه.
func _broadcast_teams() -> void:
	for pid in _authed:
		_team_state.rpc_id(pid, _teams, _rdy)
	teams_changed.emit()


@rpc("authority", "reliable")
func _team_state(snap: Dictionary, rdy: Dictionary = {}) -> void:
	_teams = snap
	_rdy = rdy
	teams_changed.emit()


## زر "مستعد" / "إلغاء الاستعداد" (لازم تكون اخترت فريق).
func fps_request_ready(on: bool) -> void:
	if not in_room or multiplayer.multiplayer_peer == null:
		return
	if multiplayer.is_server():
		_ready_set(1, on)
	else:
		_ready_req.rpc_id(1, on)


@rpc("any_peer", "reliable")
func _ready_req(on: bool) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not _authed.has(id):
		return
	_ready_set(id, on)


func _ready_set(id: int, on: bool) -> void:
	if on and not _teams.has(id):
		return
	if on:
		_rdy[id] = true
	else:
		_rdy.erase(id)
	_broadcast_teams()


## true لو كل اللاعبين بالروم اخترو فريق وضغطوا مستعد.
func all_ready() -> bool:
	if _names.is_empty():
		return false
	for pid in _names:
		if not _teams.has(pid) or not bool(_rdy.get(pid, false)):
			return false
	return true


@rpc("authority", "reliable")
func _team_res(team: String, ok: bool) -> void:
	team_result.emit(team, ok)
