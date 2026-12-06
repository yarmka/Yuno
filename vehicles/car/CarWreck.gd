extends "res://vehicles/car/CarExit.gd"


# ───────────── RPG blast ─────────────

## Called by ExplosionFx on EVERY device (the blast is broadcast). The car is thrown away from the blast a little and tumbles by the
## place that was hit (the side nearest the blast lifts: side hit = rolls over, front / back hit = tips end over end). The player who
## drives it on this device dies at once (his kill reward goes to the shooter through LanNet.local_died, like any player kill).
## A copy of somebody else's car (_remote) is thrown locally too, so everybody sees the same thing; its driver dies on his own device.
func blast_hit(blast: Vector3, _shooter: int = 0) -> void:
	if chassis == null or _righting:
		return
	var com := chassis.global_position + Vector3.UP * 0.5
	var d := com.distance_to(blast)
	if d > BLAST_RADIUS:
		return
	var k := clampf(1.0 - d / BLAST_RADIUS, 0.2, 1.0)
	if _dmg != null:
		_dmg.blast(blast, k)   # parts near the blast break off
	if _glass != null:
		_glass.blast(blast, k)   # close windows are blown out, far ones crack
	var away := com - blast
	away.y = 0.0
	if away.length() < 0.3:
		away = -chassis.global_transform.basis.z
	away = away.normalized()
	var p := _player()
	var pg := _player()
	if gunner_local and pg != null and not pg.is_dead():
		pg.call("blast_hit", 999.0, Vector3.UP, 3.0)
	if _drive and p != null and not p.is_dead():
		p.call("blast_hit", 999.0, (away + Vector3.UP * 0.6).normalized(), 3.0)   # the driver dies; Car._process() then aborts the sequence
	if _remote:
		_remote = false
		_rem_spd = 0.0
		_net_quiet()
	chassis.freeze = false
	_blast_fly = not (_drive and p != null and not p.is_dead())   # a driver who survived (god mode) keeps driving: only the push applies
	_blast_t = 0.0
	_blast_still = 0.0
	_wrecked_t = 0.0
	chassis.linear_velocity = chassis.linear_velocity * 0.3 + away * lerpf(5.0, 9.0, k) + Vector3.UP * lerpf(3.0, 6.0, k)
	# the side facing the blast goes up: UP x away is the axis that lifts it (side hit -> roll, front / back hit -> pitch)
	chassis.angular_velocity = Vector3.UP.cross(away) * lerpf(2.5, 6.0, k) + Vector3.UP * randf_range(-1.2, 1.2)
	_crash_sparks(1.0)


func _blast_update(delta: float, grounded := 0) -> void:
	_blast_t += delta
	global_transform = chassis.global_transform
	var calm := chassis.linear_velocity.length() < 0.4 and chassis.angular_velocity.length() < 0.4
	# it may only freeze when it really rests on the ground (before: after 9 s it froze even in mid-air or sunk into the road)
	var low := grounded >= 2 or chassis.get_contact_count() > 0 or _ground_near()
	_blast_still = _blast_still + delta if (calm and _blast_t > 0.6 and low) else 0.0
	if _blast_still < 0.8 and not (_blast_t >= 25.0 and low):
		return
	chassis.linear_velocity = Vector3.ZERO
	chassis.angular_velocity = Vector3.ZERO
	chassis.freeze = true
	_blast_fly = false
	global_transform = chassis.global_transform
	if chassis.global_transform.basis.y.y < 0.5 and not _burnt:   # lies on its roof / side: a wreck for a while, then it is set back on its wheels (a burnt one stays)
		_wrecked_t = WRECK_RESTORE_S


func is_burnt() -> bool:
	return _burnt


static func _is_inside_part(mi: MeshInstance3D, root: Node) -> bool:
	var n: Node = mi
	while n != null and n != root:
		var nm := String(n.name).to_lower()
		for k in ["interior", "dashboard", "seat", "steering", "engine", "underbody", "cabin", "carpet"]:
			if nm.contains(k):
				return true
		n = n.get_parent()
	if mi.mesh != null and mi.mesh.get_surface_count() > 0:
		var all := true
		for si in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(si)
			var mn := String(m.resource_name).to_lower() if m != null else ""
			if not (mn.contains("interior") or mn.contains("seat") or mn.contains("engine")):
				all = false
				break
		return all
	return false


## The car exploded (CarDamage): the paint is covered with sooty black PATCHES (the colour still shows between them), the inside of the car, the seats
## and the engine are burnt completely black. The car can no longer be entered or driven.
func set_burnt() -> void:
	if _burnt or _model == null:
		return
	_burnt = true
	_wrecked_t = 0.0
	_update_lamps()
	if _soot_shader == null:
		_soot_shader = Shader.new()
		_soot_shader.code = SOOT_SHADER
		_soot_full = ShaderMaterial.new()
		_soot_full.shader = _soot_shader
		_soot_full.set_shader_parameter("xf", Projection(Transform3D.IDENTITY))
		_soot_full.set_shader_parameter("full", 1.0)
	var inv := global_transform.affine_inverse()
	for n in _model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or bool(mi.get_meta("glass_pane", false)):
			continue
		mi.set_meta("burnt", true)
		if _is_inside_part(mi, _model):
			mi.material_overlay = _soot_full
		else:
			var sm := ShaderMaterial.new()
			sm.shader = _soot_shader
			sm.set_shader_parameter("xf", Projection(inv * mi.global_transform))
			sm.set_shader_parameter("coverage", randf_range(0.46, 0.54))
			mi.material_overlay = sm
	_set_prompt(false)


## The car is called again from the phone (CarSystem): new parts, new windows, clean paint, no fire.
func repair_wreck() -> void:
	_fix_tyres()   # new tyres whenever the car is called again
	if not _burnt and (_dmg == null or not is_instance_valid(_dmg) or _dmg.hp >= _dmg.max_hp):
		return
	_burnt = false
	_update_lamps()
	for n in _model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi != null and bool(mi.get_meta("burnt", false)):
			mi.material_overlay = null
			mi.set_meta("burnt", false)
	if _dmg != null and is_instance_valid(_dmg):
		_dmg.repair()
	_snow_mat = null   # the snow overlay is made again by _update_car_snow
	_car_snow = 0.0


func _restore_upright() -> void:
	var xf := chassis.global_transform
	var z := Vector3(xf.basis.z.x, 0.0, xf.basis.z.z)
	var yaw: float = atan2(z.x, z.z) if z.length() > 0.25 else atan2(xf.basis.x.x, xf.basis.x.z) - PI * 0.5
	var q := PhysicsRayQueryParameters3D.create(xf.origin + Vector3.UP * 3.0, xf.origin + Vector3.DOWN * 12.0, 1)
	q.exclude = _ex()
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var gy: float = (hit["position"] as Vector3).y + 0.55 if not hit.is_empty() else xf.origin.y
	global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(xf.origin.x, gy, xf.origin.z))
	chassis.global_transform = global_transform
