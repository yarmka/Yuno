extends "res://vehicles/helicopter/HeliNet.gd"


func _ready() -> void:
	if not net_puppet:
		add_to_group("helicopters")
	process_priority = 900   # runs after the players: the seated pilot's body is placed last
	if net_puppet:
		add_to_group("heli_puppets")
		if String(name).begins_with("NetHeli_"):
			_owner_peer = int(String(name).substr(8))
	var mdl := get_node_or_null("Model")
	_main_rotor = (mdl.find_child("MainRotor", true, false) as Node3D) if mdl != null else null
	_tail_rotor = (mdl.find_child("TailRotor", true, false) as Node3D) if mdl != null else null
	_build_chassis()
	_build_rotor()
	_ensure_blade_state()
	_build_tail()
	_build_loop_sound()
	_build_light()
	_gun = HeliGun.new()
	_gun.name = "HeliGun"
	_gun.heli = self
	add_child(_gun)
	if net_puppet:
		chassis.freeze = true
		visible = false   # shown when the first packet arrives


func _build_chassis() -> void:
	var body := HeliBody.new()
	body.heli = self
	body.name = "HeliChassis"
	body.top_level = true                 # moves on its own; this node copies its pose (see _physics_process)
	body.mass = MASS
	body.collision_layer = 1              # the world layer (the player and bullets hit it)
	body.collision_mask = 1
	body.can_sleep = false
	body.continuous_cd = true
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = COM
	body.inertia = INERTIA
	body.gravity_scale = 1.0
	body.linear_damp = 0.0
	body.angular_damp = 0.6
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	body.contact_monitor = true               # needed by HeliBody (tail hits) and the diagnostics
	body.max_contacts_reported = 8
	var pm := PhysicsMaterial.new()
	pm.friction = 0.9
	pm.bounce = 0.0
	body.physics_material_override = pm
	add_child(body)
	body.global_transform = global_transform
	body.freeze = true                    # parked until somebody sits in
	chassis = body
	# simple convex shapes: cabin + skids, tail boom (the blades are NOT physics shapes: they are tested by rays, see _blade_collisions)
	_cs_cabin = _add_box(body, Vector3(2.7, 2.3, 4.0), Vector3(0.0, 1.15, 0.0))
	_cs_tail.append(_add_box(body, Vector3(0.5, 0.9, 5.2), Vector3(0.0, 1.9, -3.1)))
	_cs_tail.append(_add_box(body, Vector3(0.3, 1.6, 0.9), Vector3(0.0, 2.5, -4.9)))


## If the rotor mesh could not be split (model changed), the blade logic still runs (without visible blades) instead of crashing.
func _ensure_blade_state() -> void:
	if not _blade_alive.is_empty():
		return
	for i in BLADE_COUNT:
		_blade_hp.append(BLADE_HP)
		_blade_alive.append(true)
		_blade_touch.append(false)
		_prev_loc.append([])
		var ang := deg_to_rad(BLADE_A0) + TAU * float(i) / float(BLADE_COUNT)
		_blade_dir.append(Vector3(cos(ang), 0.0, sin(ang)))
		_blade_centre.append(Vector3.ZERO)


func _mesh_of(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n as MeshInstance3D
	for c in n.get_children():
		var m := _mesh_of(c)
		if m != null:
			return m
	return null


## The ORIGINAL main-rotor mesh (the correct one, on top of the mast) is cut by triangles into the hub + 5 separate blades, so every blade
## can droop / break off alone and the model looks exactly the same as before.
func _build_rotor() -> void:
	var model := get_node_or_null("Model") as Node3D
	if model == null or _main_rotor == null:
		return
	var src_mi := _mesh_of(_main_rotor)
	if src_mi == null or src_mi.mesh == null:
		return
	var src: Mesh = src_mi.mesh
	var meshes: Array[ArrayMesh] = []
	for g in BLADE_COUNT + 1:
		meshes.append(ArrayMesh.new())
	_blade_mat = null
	var a0 := deg_to_rad(BLADE_A0)
	var bb: Array = []                                   # per blade: [min, max] of the vertices
	for g in BLADE_COUNT:
		bb.append([Vector3(1e9, 1e9, 1e9), Vector3(-1e9, -1e9, -1e9)])
	for sidx in src.get_surface_count():
		var arr := src.surface_get_arrays(sidx)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var us: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if idx.is_empty():
			idx = PackedInt32Array(range(vs.size()))
		var gv: Array = []
		var gn: Array = []
		var gu: Array = []
		for g in BLADE_COUNT + 1:
			gv.append([])
			gn.append([])
			gu.append([])
		for t in range(0, idx.size() - 2, 3):
			var c := (vs[idx[t]] + vs[idx[t + 1]] + vs[idx[t + 2]]) / 3.0
			var g := 0
			if Vector2(c.x, c.z).length() >= HUB_R:
				var k := posmod(roundi((atan2(c.z, c.x) - a0) / (TAU / float(BLADE_COUNT))), BLADE_COUNT)
				g = 1 + k
			for q in 3:
				var vi := idx[t + q]
				(gv[g] as Array).append(vs[vi])
				if not ns.is_empty():
					(gn[g] as Array).append(ns[vi])
				if not us.is_empty():
					(gu[g] as Array).append(us[vi])
				if g > 0:
					var bmm: Array = bb[g - 1]
					bmm[0] = (bmm[0] as Vector3).min(vs[vi])
					bmm[1] = (bmm[1] as Vector3).max(vs[vi])
		var mat: Material = src_mi.get_active_material(sidx)
		if mat is StandardMaterial3D and _blade_mat == null:
			_blade_mat = (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
			_blade_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		for g in BLADE_COUNT + 1:
			var gva := PackedVector3Array(gv[g])
			if gva.is_empty():
				continue
			var ar := []
			ar.resize(Mesh.ARRAY_MAX)
			ar[Mesh.ARRAY_VERTEX] = gva
			if not (gn[g] as Array).is_empty():
				ar[Mesh.ARRAY_NORMAL] = PackedVector3Array(gn[g])
			if not (gu[g] as Array).is_empty():
				ar[Mesh.ARRAY_TEX_UV] = PackedVector2Array(gu[g])
			meshes[g].add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ar)
			if g == 0 and mat != null:
				meshes[g].surface_set_material(meshes[g].get_surface_count() - 1, mat)
	for g in BLADE_COUNT + 1:
		if meshes[g].get_surface_count() == 0:
			push_warning("Helicopter: rotor mesh could not be split (group %d empty): the original rotor is kept" % g)
			_blade_mat = null
			return                                   # the original MainRotor stays visible and keeps spinning (see _physics_process)
	if _blade_mat == null:
		_blade_mat = StandardMaterial3D.new()
		_blade_mat.albedo_color = Color(0.07, 0.07, 0.08, 1.0)
		_blade_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_debris_mat = _blade_mat.duplicate() as StandardMaterial3D
	_debris_mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	_rotor = Node3D.new()
	_rotor.name = "BladeRotor"
	_rotor.position = Vector3(0.0, ROTOR_Y, 0.0)
	model.add_child(_rotor)
	var hub := MeshInstance3D.new()
	hub.mesh = meshes[0]
	_rotor.add_child(hub)
	for i in BLADE_COUNT:
		var mi := MeshInstance3D.new()
		mi.mesh = meshes[1 + i]
		mi.material_override = _blade_mat
		_rotor.add_child(mi)
		_blade_mi.append(mi)
		_blade_mesh.append(meshes[1 + i])
		var bmm: Array = bb[i]
		_blade_centre.append(((bmm[0] as Vector3) + (bmm[1] as Vector3)) * 0.5)
		var ang := a0 + TAU * float(i) / float(BLADE_COUNT)
		_blade_dir.append(Vector3(cos(ang), 0.0, sin(ang)))
		_blade_hp.append(BLADE_HP)
		_blade_alive.append(true)
		_blade_touch.append(false)
		_prev_loc.append([])
	_main_rotor.queue_free()                     # the baked one-piece rotor is replaced for good (it can never be seen twice)
	_main_rotor = null
	# rotor disc: a flat transparent disc that appears with the rotor speed
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
uniform float strength = 0.0;
uniform float radius = 4.3;
varying vec3 lp;
void vertex() { lp = VERTEX; }
void fragment() {
	float r = length(lp.xz) / radius;
	if (r > 1.0) { discard; }
	float a = atan(lp.z, lp.x);
	float ring = smoothstep(0.1, 0.3, r) * (1.0 - smoothstep(0.9, 1.0, r)) * (0.35 + 0.65 * r);
	float streak = 0.85 + 0.15 * sin(a * 7.0 + TIME * 40.0);
	ALBEDO = vec3(0.14, 0.15, 0.17);
	ALPHA = strength * ring * streak * 0.62;
}"""
	_disc_mat = ShaderMaterial.new()
	_disc_mat.shader = sh
	_disc_mat.set_shader_parameter("radius", DISC_RADIUS)
	_disc = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(DISC_RADIUS * 2.0, DISC_RADIUS * 2.0)
	_disc.mesh = pm
	_disc.material_override = _disc_mat
	_disc.position = Vector3(0.0, HUB_Y + 0.03, 0.0)
	_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_disc.visible = false
	model.add_child(_disc)


func _build_light() -> void:
	_light = SpotLight3D.new()
	_light.name = "SearchLight"
	_light.position = Vector3(0.0, 0.6, 1.9)
	_light.rotation_degrees = Vector3(-25.0, 180.0, 0.0)    # spot looks along -Z: turn it to the nose (+Z) and a little down
	_light.spot_range = 70.0
	_light.spot_angle = 26.0
	_light.light_energy = 6.0
	_light.shadow_enabled = false
	_light.visible = false
	add_child(_light)


func _add_box(body: RigidBody3D, size: Vector3, centre: Vector3) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position = centre
	body.add_child(cs)
	return cs


func _build_loop_sound() -> void:
	_snd_loop = _snd_player("heli_loop", true)
	_snd_blades = _snd_player("heli_blades", true)
	_snd_wind = _snd_player("heli_wind", true)
	_snd_start = _snd_player("heli_start", false)
	_snd_stop = _snd_player("heli_stop", false)
	if GameSfx.has("heli_warning"):
		var ws: AudioStream = GameSfx.looped("heli_warning")
		if ws != null:
			_snd_warn = AudioStreamPlayer.new()
			_snd_warn.stream = ws
			_snd_warn.volume_db = -80.0
			_snd_warn.bus = GameSfx.bus_name()
			add_child(_snd_warn)
