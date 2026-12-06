extends "res://weapons/controller/WeaponHud.gd"


func _apply_tune() -> void:
	pass # القيم تُقرأ كل إطار في _process


func _load_tune() -> void:
	var c := ConfigFile.new()
	if c.load(CFG) != OK:
		return
	if int(c.get_value("meta", "ver", 0)) < TUNE_VERSION:
		return # ضبط قديم لتموضع قديم للسلاح: نتجاهله ونبدأ من القيم الافتراضية الجديدة
	for m in ["fp", "tp"]:
		tune[m]["pos"] = c.get_value(m, "pos", Vector3.ZERO)
		tune[m]["rot"] = c.get_value(m, "rot", Vector3.ZERO)
		tune[m]["scale"] = float(c.get_value(m, "scale", 1.0))


func save_tune() -> void:
	var c := ConfigFile.new()
	c.set_value("meta", "ver", TUNE_VERSION)
	for m in ["fp", "tp"]:
		c.set_value(m, "pos", tune[m]["pos"])
		c.set_value(m, "rot", tune[m]["rot"])
		c.set_value(m, "scale", tune[m]["scale"])
	c.save(CFG)
	print("WEAPON TUNE: ", tune)


func _warm_all() -> void:
	await _warm_all_inner()
	warm_done = true


func _warm_all_inner() -> void:
	if _warmed or _is_puppet or equipped or player == null:
		return
	_warmed = true
	_set_rifle(true)
	_set_rifle(false)
	# one heavy step per frame (all in one frame = a long freeze); stops at once if the player already took a weapon
	for wid in ["rpg", "sniper", "pistol", "shotgun", "uzi", "akm", "m4"]:
		await get_tree().process_frame
		if equipped or not is_inside_tree():
			return
		_select_weapon(wid)   # built now (it used to be built on the first selection = a big stutter)
	await get_tree().process_frame
	_copy_queue.clear()
	for wd in WeaponDB.LIST:
		WeaponDB.icon(String(wd["id"]))   # wheel / minimap icons loaded now
	await get_tree().process_frame
	var root := _scene_root()
	if root != null:
		var vp := ExplosionFx.warm(root)
		var rk = Rocket.new()
		rk.setup(ExplosionFx.WARM_POS + Vector3(0.0, 0.0, -3.0), Vector3.FORWARD, player.get_rid(), false)
		if vp != null:
			vp.add_child(rk)
		else:
			root.add_child(rk)
		rk.set_process(false)
		rk.set_physics_process(false)
		# two very faint lights stay on the player: surfaces around him already use the "lit by 1-2 omni lights" shader variants,
		# so the first real muzzle-flash / rocket light does not force a recompile of everything nearby
		for i in 2:
			var wl := OmniLight3D.new()
			wl.omni_range = 5.0
			wl.light_energy = 0.02
			wl.light_color = Color(1.0, 0.62, 0.28)
			wl.shadow_enabled = false
			player.add_child(wl)
			# full test (Release, 1.0 scale): ONE of these faint lights cost 11.9 ms of GPU (energy does not matter: every surface within 5 m runs the
			# per-pixel light loop). They only need to exist while the pipelines for the "lit by 1-2 omni lights" variants compile, then they go.
			get_tree().create_timer(2.5).timeout.connect(func():
				if is_instance_valid(wl):
					wl.queue_free())
		get_tree().create_timer(0.3).timeout.connect(func():
			if is_instance_valid(rk):
				rk.queue_free())
## Per-weapon model size factor (the Beretta GLB is a little longer than Y Bot's arm).
## Tuning-panel offset; for the Beretta the forward push is dropped (its hands are already at arm's length from the shoulders).
func _wpos(t: Dictionary, id: String) -> Vector3:
	var v := Vector3(t["pos"])
	if id == "pistol":
		v.z = 0.0
	return v


func _wscale(id: String) -> float:
	return PistolGrip.SCALE if id == "pistol" else 1.0


func _rpg_size_fix(wid: String, ae: float) -> float:
	return 1.0 # حجم السلاح ثابت دائماً (حُذف التعويض المتغير حسب الكاميرا)
	if wid != "rpg" or _ik == null or _ik.rig == null:
		return 1.0
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return 1.0
	var mid: Vector3 = _ik.rig.global_transform * ((_ik.grip_anchor + _ik.grip_muzzle) * 0.5)
	var apparent: float = cam.global_position.distance_to(mid) * tan(deg_to_rad(cam.fov) * 0.5)
	if _rpg_ref_d <= 0.0:
		_rpg_ref_d = apparent
	elif ae < 0.02:
		_rpg_ref_d = lerpf(_rpg_ref_d, apparent, 0.25) # at rest: follows camera mode changes, never while aiming
	return clampf(apparent / maxf(_rpg_ref_d, 0.001), 0.3, 1.8)
