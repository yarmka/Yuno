extends "res://world/net/NetBuilding.gd"


func _on_mine_state(id: String) -> void:
	_my_mining = not id.is_empty()
	if in_room and _build_has_peers():
		_mine_gear.rpc(_my_mining)


@rpc("any_peer", "call_remote", "reliable", 9)
func _mine_gear(on: bool) -> void:
	if not _build_sender_ok():
		return
	_gear_flags[multiplayer.get_remote_sender_id()] = on


## ضربة معول عندي (MineGear): الباقون يشوفون أنميشن الضربة عندي.
func send_mine_swing() -> void:
	if in_room and _build_has_peers():
		_mine_swing.rpc()


@rpc("any_peer", "call_remote", "reliable", 9)
func _mine_swing() -> void:
	if not _build_sender_ok():
		return
	var av: CharacterPlayer = _avatars.get(multiplayer.get_remote_sender_id())
	if av != null and is_instance_valid(av) and av.has_method("puppet_mine_swing"):
		av.call("puppet_mine_swing")


## عرق خام تغيّرت صحته عندي (MineVeins._damage). hp = 0 تعني انكسر.
func send_vein(cave_id: String, idx: int, hp: int) -> void:
	if not in_room or multiplayer.multiplayer_peer == null:
		return
	_vein_db["%s:%d" % [cave_id, idx]] = [hp, Time.get_ticks_msec()]
	if _build_has_peers():
		_vein.rpc(cave_id, idx, hp)


@rpc("any_peer", "call_remote", "reliable", 9)
func _vein(cave_id: String, idx: int, hp: int) -> void:
	if not _build_sender_ok() or cave_id.length() > 40 or idx < 0 or idx > 99 or hp < 0 or hp > 99 or not _rl_ok("vein", multiplayer.get_remote_sender_id(), 20.0, 40.0):
		return
	var key := "%s:%d" % [cave_id, idx]
	_vein_db[key] = [hp, Time.get_ticks_msec()]
	if not MineVeins.net_apply(cave_id, idx, hp, 0, true):
		_pending_veins[key] = [hp, 0, Time.get_ticks_msec()]


func _vein_snapshot_data() -> Dictionary:
	var out: Dictionary = {}
	var now := Time.get_ticks_msec()
	for key in _vein_db:
		var e: Array = _vein_db[key]
		var age: int = now - int(e[1])
		if int(e[0]) > 0 or age < 260000:   # a broken vein is back after its respawn time (240 s at most)
			out[key] = [int(e[0]), age]
	return out


@rpc("authority", "call_remote", "reliable", 9)
func _vein_snapshot(d: Dictionary) -> void:
	var now := Time.get_ticks_msec()
	for key in d:
		var e = d[key]
		if not (e is Array) or (e as Array).size() < 2:
			continue
		_vein_db[String(key)] = [int(e[0]), now - int(e[1])]
		_pending_veins[String(key)] = [int(e[0]), int(e[1]), now]
	_flush_pending_net(0.0)


## بناء وعروق وصلت قبل أن يجهز الماب عندي: تنتظر هنا وتتطبق أول ما يظهر لاعبي والكهوف.
func _flush_pending_net(delta: float) -> void:
	_pending_net_t -= delta
	if _pending_net_t > 0.0:
		return
	_pending_net_t = 0.4
	if get_tree().get_first_node_in_group("player") == null:
		return   # the map is not ready yet
	for bid in _pending_build.keys():
		_pending_build.erase(bid)
		_build_spawn_now(String(bid))
	var now := Time.get_ticks_msec()
	for key in _pending_veins.keys():
		var e: Array = _pending_veins[key]
		var parts := String(key).rsplit(":", true, 1)
		if parts.size() != 2:
			_pending_veins.erase(key)
			continue
		var age: int = int(e[1]) + (now - int(e[2]))
		if MineVeins.net_apply(String(parts[0]), int(parts[1]), int(e[0]), age, false):
			_pending_veins.erase(key)
		elif age > 300000:
			_pending_veins.erase(key)
