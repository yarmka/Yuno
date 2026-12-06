extends "res://vehicles/car/CarPassengerNet.gd"


func _rel(n: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var c: Node = n
	while c != null and c != self:
		if c is Node3D:
			t = (c as Node3D).transform * t
		c = c.get_parent()
	return t


func _aabb_of(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var list: Array = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		list.append(root)
	for mi in list:
		var m := mi as MeshInstance3D
		var xf := _rel(m)
		var a := m.get_aabb()
		for i in 8:
			var p: Vector3 = xf * a.get_endpoint(i)
			if first:
				out = AABB(p, Vector3.ZERO)
				first = false
			else:
				out = out.expand(p)
	return out


func _door_rot(f: float) -> Transform3D:
	return Transform3D(Basis.IDENTITY, _hinge) * Transform3D(Basis(Vector3.UP, deg_to_rad(-DOOR_OPEN_DEG) * f), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -_hinge)


## the door rot of a seat on side s (+1 = driver's side), dz = metres the seat row is moved back: the hinge and the swing direction are mirrored for s = -1
func _door_rot_s(f: float, s: int, dz: float) -> Transform3D:
	var hg := Vector3(_hinge.x * float(s), 0.0, _hinge.z + dz)
	return Transform3D(Basis.IDENTITY, hg) * Transform3D(Basis(Vector3.UP, deg_to_rad(-DOOR_OPEN_DEG) * f * float(s)), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -hg)


func set_door(f: float) -> void:
	_door_f = clampf(f, 0.0, 1.0)
	if _door == null:
		return
	_door.transform = _door_parent.affine_inverse() * _door_rot(_door_f) * _door_parent * _door_rest


## the handle moves with the door
func handle_world() -> Vector3:
	return to_global(_door_rot(_door_f) * handle_pos)


# ───────────── UI: zone button + fade ─────────────

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 30
	add_child(_layer)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.visible = false   # a see-through full-screen rect is still drawn over every pixel (one per car!)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_fade)


func _fade_to(a: float, dur: float = 0.2) -> void:
	var tw := create_tween()
	tw.tween_method(_set_fade_alpha, _fade.color.a, a, dur)
	await tw.finished


func _set_fade_alpha(a: float) -> void:
	_fade.color.a = a
	_fade.visible = a > 0.001


func _player() -> CharacterPlayer:
	var p := get_tree().get_first_node_in_group("player") as CharacterPlayer
	return p if p != null and not p.is_puppet else null


func _in_zone(p: CharacterPlayer) -> bool:
	var l := to_local(p.global_position)
	return absf(l.x) < zone_half.x and absf(l.z) < zone_half.y


## the "get in" button only shows when the player stands right next to the driver's door (about 1.2 m from the handle)
func _near_door(p: CharacterPlayer) -> bool:
	var l := to_local(p.global_position)
	return absf(l.y) < 2.0 and Vector2(l.x - (handle_pos.x + 0.5), l.z - handle_pos.z).length() < 1.2


## the driver's door was shot / crashed / blown off (CarDamage): there is nothing to grab or to open
func _door_gone() -> bool:
	return _dmg != null and is_instance_valid(_dmg) and _dmg.is_part_gone("Driver_Door")


func _on_button() -> void:
	if _busy or _bailing or _remote or _cin != 0 or _blast_fly or _wrecked_t > 0.0 or _burnt:
		return
	var p := _player()
	if p == null or p.is_dead():
		return
	if _gunner_free(p):
		_gunner_enter(p)
	elif _pass_free(p) >= 0:
		_pass_enter(p, _pass_free(p))
	elif state == S.IDLE and not _flooded and not p.car_busy and not p.is_down() and _near_door(p):
		_enter(p)
	elif state == S.SEATED:
		if _flipped or _righting:
			return   # flipped over: no getting out
		if _in_water or _flooded:
			_water_exit(p)   # in the water: he just slips out beside the car and swims (no ragdoll: it flung him around, killed him and sent him out of the map)
			return
		if _speed() > EXIT_MAX_SPEED:
			_bail_out(p)   # still moving: he does not wait, he throws the door open and falls out (CarExit._bail_out)
			return
		_exit(p)
