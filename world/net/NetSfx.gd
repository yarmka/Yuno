extends "res://world/net/NetProcess.gd"


## A sound of mine (reload part, empty click, equip, scope zoom): the others hear it from where I stand, if they are near.
func send_sfx(kind: String, pos: Vector3, vol: float, pitch: float) -> void:
	if not in_room or multiplayer.multiplayer_peer == null or multiplayer.get_peers().is_empty():
		return
	_sfx.rpc(kind, pos, vol, pitch)


@rpc("any_peer", "unreliable")
func _sfx(kind: String, pos: Vector3, vol: float, pitch: float) -> void:
	if multiplayer.is_server() and not _authed.has(multiplayer.get_remote_sender_id()):
		return
	if not SFX_ALLOWED.has(kind):
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_to(pos) > 50.0:
		return
	_later(multiplayer.get_remote_sender_id(), WeaponSfx.play_at.bind(self, kind, pos, clampf(vol, -30.0, 0.0), clampf(pitch, 0.5, 2.0)))


## My sniper laser dot (world position of what I aim at) for the other players.
func send_laser(pos: Vector3, on: bool) -> void:
	if not in_room or multiplayer.multiplayer_peer == null or multiplayer.get_peers().is_empty():
		return
	_laser.rpc(pos, on)


@rpc("any_peer", "unreliable")
func _laser(pos: Vector3, on: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and not _authed.has(id):
		return
	var e: Array = _laser_dots.get(id, [])
	if e.is_empty():
		var d := ScopeFx.make_dot()
		add_child(d)
		e = [d, 0]
		_laser_dots[id] = e
	var dot: MeshInstance3D = e[0]
	if not is_instance_valid(dot):
		_laser_dots.erase(id)
		return
	dot.visible = on
	if on:
		var cam := get_viewport().get_camera_3d()
		var dist: float = cam.global_position.distance_to(pos) if cam != null else 50.0
		var k: float = ScopeFx.dot_size(dist)
		var nrm := Vector3.UP
		if cam != null:
			# find the surface normal under the dot so it lies flat on it
			var dir := (pos - cam.global_position).normalized()
			var q := PhysicsRayQueryParameters3D.create(cam.global_position, pos + dir * 0.5)
			var rh := get_viewport().get_world_3d().direct_space_state.intersect_ray(q)
			if not rh.is_empty():
				nrm = rh["normal"]
			else:
				nrm = -dir
		ScopeFx.place_dot(dot, pos, nrm, cam.global_position if cam != null else pos + Vector3.UP, k)
		e[1] = Time.get_ticks_msec()


func _hide_stale_lasers() -> void:
	var now := Time.get_ticks_msec()
	for id in _laser_dots.keys():
		var e: Array = _laser_dots[id]
		if not is_instance_valid(e[0]):
			_laser_dots.erase(id)
		elif (e[0] as MeshInstance3D).visible and now - int(e[1]) > 500:
			(e[0] as MeshInstance3D).visible = false
