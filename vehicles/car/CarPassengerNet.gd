extends "res://vehicles/car/CarPassengers.gd"


func net_passenger(sender: int, seat: int, on: bool, av: CharacterPlayer, extra: Array = []) -> void:
	if seats == null or sender == _my_peer():
		return
	if not on:
		_drop_remote_passenger(sender)
		return
	if seat < 0 or seat >= seats.count() or not seats.is_passenger_seat(seat):
		return
	var cur: int = seats.occupant(seat)
	if cur != 0 and cur != sender:
		if sender > cur:
			return   # two players took the seat at once: the lower id keeps it
		if cur == _my_peer():
			pass_leave(true)   # I lose the seat to the lower id
		else:
			_drop_remote_passenger(cur)
	if not seats.claim(seat, sender):
		return
	var old: Dictionary = _rpass.get(sender, {})
	if not old.is_empty() and av != old["av"]:
		_drop_remote_passenger(sender)
		seats.claim(seat, sender)
		old = {}
	var e: Dictionary = {"seat": seat, "age": 0.0, "av": av, "phase": 2, "t": 0.0, "vis": Transform3D.IDENTITY, "vcur": null,
		"lap": 1.0, "leg": 1.0, "cy": 0.0, "hwL": 0.0, "hwR": 0.0, "door": 0.0}
	if not old.is_empty():
		e["vcur"] = old.get("vcur", null)
		e["mod"] = old.get("mod", null)
	if extra.size() >= 9 and extra[2] is Transform3D:
		e["phase"] = int(extra[0])
		e["t"] = float(extra[1])
		e["vis"] = extra[2]
		e["lap"] = float(extra[3])
		e["leg"] = float(extra[4])
		e["cy"] = float(extra[5])
		e["hwL"] = float(extra[6])
		e["hwR"] = float(extra[7])
		e["door"] = float(extra[8])
	_rpass[sender] = e


func _drop_remote_passenger(peer: int) -> void:
	var drop_seat: int = seats.seat_of(peer)
	seats.release_peer(peer)
	if drop_seat > 0 and _sdoors.has(drop_seat):
		_set_pdoor(0.0, drop_seat)   # his door must not stay open
	var e: Dictionary = _rpass.get(peer, {})
	_rpass.erase(peer)
	var av = e.get("av", null)
	if av != null and is_instance_valid(av):
		av.visual_root.visible = true
		if av.has_meta("car_clip"):
			av.remove_meta("car_clip")
			if av._anim_player != null:
				av._anim_player.stop()
			if av._anim_tree != null:
				av._anim_tree.active = true
			av.visual_root.position = av.get_meta("car_vpos", Vector3.ZERO)
			var vb: Basis = av.visual_root.global_basis   # stand him upright again, keeping only his heading
			av.visual_root.global_rotation = Vector3(0.0, atan2(vb.z.x, vb.z.z), 0.0)
			var m = e.get("mod", null)
			if m != null and is_instance_valid(m):
				m.clear_targets()
				m.take_snapshot()
				m.blend_out = 1.0


func _pass_net_tick(delta: float) -> void:
	for peer in _rpass.keys():
		var e: Dictionary = _rpass[peer]
		e["age"] += delta
		var av = e["av"]
		if e["age"] > 1.0 or av == null or not is_instance_valid(av) or _burnt or not visible:
			_drop_remote_passenger(peer)
			continue
		_pass_puppet(e, av, delta)


## the copy of another player's passenger: plays the same clip (mirrored on the right side), same IK / door, glued to the drawn car
func _pass_puppet(e: Dictionary, av: CharacterPlayer, delta: float) -> void:
	if av._anim_player == null or av._anim_tree == null or av._target_skeleton == null:
		return
	var i := int(e["seat"])
	var s: int = seats.sides[i]
	var phase := int(e["phase"])
	var base := "exit_car" if phase == 3 else "enter_car"
	var path := CLIP_EXIT if phase == 3 else CLIP_ENTER
	var ok: bool = _ensure_clip(av, path, base) if s > 0 else _ensure_clip_m(av, path, base)
	if not ok:
		return
	var key := base if s > 0 else base + "_m"
	var ap: AnimationPlayer = av._anim_player
	if String(av.get_meta("car_clip", "")) != key:
		if not av.has_meta("car_clip"):
			av.set_meta("car_vpos", av.visual_root.position)
		av.set_meta("car_clip", key)
		av._anim_tree.active = false
		ap.play(key)
		ap.pause()
	var clen := ap.get_animation(key).length
	if phase == 2:
		e["t"] = maxf(clen - 0.02, 0.0)
	else:
		e["t"] = minf(float(e["t"]) + delta, clen)   # runs on between two packets
	var mod: CarPoseModifier = e.get("mod", null)
	if mod == null or not is_instance_valid(mod) or mod.get_parent() != av._target_skeleton:
		mod = av._target_skeleton.get_node_or_null("CarPose") as CarPoseModifier
		if mod == null:
			mod = CarPoseModifier.new()
			mod.name = "CarPose"
			av._target_skeleton.add_child(mod)
		e["mod"] = mod
	if _pass_use_door(i):
		_set_pdoor(float(e["door"]), i)
	_pass_ik_mod(mod, i, float(e["lap"]), float(e["leg"]), float(e["cy"]), {"L": float(e["hwL"]), "R": float(e["hwR"])})
	ap.seek(float(e["t"]), true)
	var vt: Transform3D = e["vis"]
	var vc = e.get("vcur", null)
	if vc == null or phase == 2:
		vc = vt
	else:
		vc = (vc as Transform3D).interpolate_with(vt, clampf(delta * 14.0, 0.0, 1.0))
	e["vcur"] = vc
	var vg: Transform3D = global_transform * (vc as Transform3D)
	av.global_position = vg.origin
	av.visual_root.global_transform = vg
	av.visual_root.visible = true
