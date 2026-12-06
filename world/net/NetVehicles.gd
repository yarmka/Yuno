extends "res://world/net/NetAvatars.gd"


## السيارات: صاحب السيارة (من يركبها) يرسل وضعها وعجلاتها وبابها وأنوارها وحركة جسمه؛ الباقون يرونها ويرون اللاعب يركب وينزل.
@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _cars_state(list: Array) -> void:
	if FpsMode.active or list.size() > CAR_BATCH:
		return
	var id := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and not _authed.has(id):
		return
	for d in list:
		if not (d is Array) or (d as Array).is_empty():
			continue
		var car := get_node_or_null(NodePath(String(d[0])))
		if car != null and car.has_method("net_apply"):
			car.call("net_apply", id, d, _avatars.get(id))


## شكل السيارة (تعديلات الكراج: ألوان، ارتفاع، نيون، ملصقات...): الحزمة السريعة _car_state ترسل توقيع الشكل فقط،
## ومن ما عنده هذا التوقيع يطلب التفاصيل من مرسل الحزمة (مرة وحدة، موثوق) فتظهر السيارة عنده بنفس شكلها.
func request_car_look(peer: int, path: String, sig: int) -> void:
	if not in_room or peer <= 0 or peer == multiplayer.get_unique_id():
		return
	_car_look_req.rpc_id(peer, path, sig)


@rpc("any_peer", "call_remote", "reliable", 9)
func _car_look_req(path: String, sig: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and not _authed.has(id):
		return
	var car := get_node_or_null(NodePath(path))
	if car == null or not car.has_method("net_look_for"):
		return
	var data: Dictionary = car.call("net_look_for", sig)
	if data.is_empty():
		return
	_car_look_set.rpc_id(id, path, sig, data)


@rpc("any_peer", "call_remote", "reliable", 9)
func _car_look_set(path: String, sig: int, data: Dictionary) -> void:
	var id := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and not _authed.has(id):
		return
	var car := get_node_or_null(NodePath(path))
	if car != null and car.has_method("net_look_set"):
		car.call("net_look_set", sig, data)


## سيارة انطلبت (من الجوال) أو انوضعت: كل اللاعبين يشوفونها فوراً حتى لو ما ركبها أحد.
func send_car_place(car: Node3D) -> void:
	if not _ready_to_send() or car == null or not car.is_inside_tree():
		return
	_car_place.rpc(str(car.get_path()), car.global_transform)
	_late_ticks = maxi(_late_ticks, 8)   # + a few repeats through the normal car packets


@rpc("any_peer", "call_remote", "reliable", 9)
func _car_place(path: String, xf: Transform3D) -> void:
	if FpsMode.active:
		return
	var id := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and not _authed.has(id):
		return
	if not (xf.origin.is_finite() and xf.basis.determinant() > 0.01):
		return
	var car := get_node_or_null(NodePath(path))
	if car != null and car.has_method("net_place"):
		car.call("net_place", id, xf)


## the gunner of an armored truck (not the driver): his device sends the gun's pose
func send_gunner(car: Node3D, on: bool, y: float, p: float, m: int) -> void:
	if not _ready_to_send() or car == null or not car.is_inside_tree():
		return
	if on:
		_gunner_state.rpc(str(car.get_path()), y, p, m)
	else:
		_gunner_off.rpc(str(car.get_path()))


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _gunner_state(path: String, y: float, p: float, m: int) -> void:
	_gunner_apply(path, true, y, p, m)


@rpc("any_peer", "call_remote", "reliable", 9)
func _gunner_off(path: String) -> void:
	_gunner_apply(path, false, 0.0, 0.0, 0)


func _gunner_apply(path: String, on: bool, y: float, p: float, m: int) -> void:
	if FpsMode.active:
		return
	var id := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and not _authed.has(id):
		return
	var car := get_node_or_null(NodePath(path))
	if car != null and car.has_method("net_gunner"):
		car.call("net_gunner", id, on, y, p, m, _avatars.get(id))


## a passenger (any seat but the driver's): his device sends the seat he sits in (heartbeat) / that he left
func send_passenger(car: Node3D, seat: int, on: bool, extra: Array = []) -> void:
	if not _ready_to_send() or car == null or not car.is_inside_tree():
		return
	if on:
		_pass_state.rpc(str(car.get_path()), seat, extra)
	else:
		_pass_off.rpc(str(car.get_path()))


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _pass_state(path: String, seat: int, extra: Array = []) -> void:
	_pass_apply(path, seat, true, extra)


@rpc("any_peer", "call_remote", "reliable", 9)
func _pass_off(path: String) -> void:
	_pass_apply(path, -1, false)


func _pass_apply(path: String, seat: int, on: bool, extra: Array = []) -> void:
	if FpsMode.active:
		return
	var id := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and not _authed.has(id):
		return
	var car := get_node_or_null(NodePath(path))
	if car != null and car.has_method("net_passenger"):
		car.call("net_passenger", id, seat, on, _avatars.get(id), extra)


func _send_cars(force: bool) -> void:
	if FpsMode.active:
		return
	var list: Array = []
	for c in get_tree().get_nodes_in_group("cars"):
		if c.has_method("net_pack"):
			var d: Array = c.call("net_pack", force)
			if not d.is_empty():
				list.append(d)
				if list.size() == CAR_BATCH:
					_cars_state.rpc(list)
					list = []
	if not list.is_empty():
		_cars_state.rpc(list)


## الهليكوبتر: جهاز من يقودها يرسل وضعها وسرعة الدوار؛ الباقون يرون نسخة منها ويرون اللاعب داخلها (جسمه يختفي ويتبع الطائرة).
@rpc("any_peer", "call_remote", "unreliable_ordered", 5)
func _heli_state(d: Array) -> void:
	if FpsMode.active:
		return
	var id := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and not _authed.has(id):
		return
	if d.size() < 5:
		return
	var h: HelicopterVehicle = _heli_puppets.get(id)
	if h == null or not is_instance_valid(h):
		h = _make_heli_puppet(id)
		if h == null:
			return
	h.net_apply(d)


func _send_heli(force: bool) -> void:
	for h in get_tree().get_nodes_in_group("helicopters"):
		if h.has_method("net_pack"):
			var d: Array = h.call("net_pack", force)
			if not d.is_empty():
				_heli_state.rpc(d)


func _make_heli_puppet(id: int) -> HelicopterVehicle:
	var ps := load("res://vehicles/helicopter/Helicopter.tscn") as PackedScene
	if ps == null or get_tree().current_scene == null:
		return null
	var h := ps.instantiate() as HelicopterVehicle
	if h == null:
		return null
	h.net_puppet = true
	h.name = "NetHeli_%d" % id
	get_tree().current_scene.add_child(h)
	_heli_puppets[id] = h
	return h


## While a remote player sits in his helicopter his own body is hidden and follows the helicopter (so his name tag flies with it).
func _heli_pos_for(id: int, pos: Vector3) -> Vector3:
	var h: HelicopterVehicle = _heli_puppets.get(id)
	if h != null and is_instance_valid(h) and h.net_piloted and h.net_age < 3.0:
		return h.global_position + Vector3.UP * 1.5
	return pos


func _update_heli_puppets() -> void:
	for id in _heli_puppets.keys():
		var h: HelicopterVehicle = _heli_puppets[id]
		if not is_instance_valid(h):
			_heli_puppets.erase(id)
			continue
		var av: CharacterPlayer = _avatars.get(id)
		if av == null or not is_instance_valid(av):
			continue
		if h.net_piloted and h.net_age < 3.0 and not h.exploded:
			av.set_meta("in_heli", true)
			av.set_meta("tp", h.global_position + Vector3.UP * 1.5)
			h.seat_puppet(av)   # he sits visibly in the cockpit (the helicopter places his body every frame)
		elif av.has_meta("in_heli"):
			av.remove_meta("in_heli")
			h.unseat_puppet(av)
