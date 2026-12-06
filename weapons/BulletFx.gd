extends RefCounted

const ExtraSfx = preload("res://audio/ExtraSfx.gd")
## Bullet visuals (all procedural, work in the Mobile renderer):
##  tracer()       a fast thin white line from the muzzle to the impact point
##  muzzle_flash() a very short flash + light at the muzzle
##  impact()       white smoke puff + a dark bullet mark on the surface
##  blood()        a small red puff where a player is hit
## Use through:  const BulletFx = preload("res://weapons/BulletFx.gd")

const GameSfx = preload("res://audio/GameSfx.gd")
const SurfaceLookup = preload("res://world/SurfaceLookup.gd")

const MAX_MARKS := 48
const MARK_LIFE := 25.0

static var _marks: Array = []
static var _tex_mark: ImageTexture
static var _tex_puff: ImageTexture
static var _tracer_mat: StandardMaterial3D
static var _flash_mat: StandardMaterial3D


# ───────────────────────────── textures ─────────────────────────────

static func _radial(size: int, inner: float, outer: float) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := (float(size) - 1.0) * 0.5
	for y in size:
		for x in size:
			var r := Vector2(float(x) - c, float(y) - c).length() / c
			var a := 1.0 - smoothstep(inner, outer, r)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)


static func _mark_texture() -> ImageTexture:
	if _tex_mark == null:
		var size := 32
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		var c := (float(size) - 1.0) * 0.5
		for y in size:
			for x in size:
				var r := Vector2(float(x) - c, float(y) - c).length() / c
				var core := 1.0 - smoothstep(0.18, 0.34, r)          # the hole
				var halo := (1.0 - smoothstep(0.30, 1.0, r)) * 0.38    # scorch around it
				var a := clampf(core * 0.95 + halo, 0.0, 1.0)
				img.set_pixel(x, y, Color(0.05, 0.05, 0.05, a))
		_tex_mark = ImageTexture.create_from_image(img)
	return _tex_mark


static func _puff_texture() -> ImageTexture:
	if _tex_puff == null:
		_tex_puff = _radial(48, 0.0, 1.0)
	return _tex_puff


# ───────────────────────────── tracer ─────────────────────────────

## Bullet speed of every gun (m/s): the tracer flies at this speed and the hit lands when the bullet arrives. Was 420 (now 0.5x).
const BULLET_SPEED := 210.0


class Tracer extends MeshInstance3D:
	var a: Vector3
	var dir: Vector3
	var total := 1.0
	var speed := 420.0
	var seg := 2.4
	var head := 0.0
	var thick := 0.012
	var up := Vector3.UP

	func _ready() -> void:
		top_level = true
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		up = Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT
		_place()

	func _process(delta: float) -> void:
		head += speed * delta
		if head - seg >= total:
			queue_free()
			return
		_place()

	func _place() -> void:
		var s0 := clampf(head - seg, 0.0, total)
		var s1 := clampf(head, 0.0, total)
		var len := maxf(s1 - s0, 0.05)
		var mid := a + dir * (s0 + s1) * 0.5
		var b := Basis.looking_at(dir, up) * Basis.from_scale(Vector3(thick, thick, len))
		global_transform = Transform3D(b, mid)


## A fast white line from `from` to `to`. cam_pos is only used to keep the line visible at long range.
static func tracer(parent: Node, from: Vector3, to: Vector3, cam_pos: Vector3 = Vector3.ZERO) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var v := to - from
	var dist := v.length()
	if dist < 0.5:
		return
	if _tracer_mat == null:
		_tracer_mat = StandardMaterial3D.new()
		_tracer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_tracer_mat.albedo_color = Color(1.0, 1.0, 0.95, 0.95)
		_tracer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_tracer_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var t := Tracer.new()
	var thick := 0.012 + (from.distance_to(cam_pos) + dist * 0.5) * 0.0006
	t.mesh = unit_box()
	t.thick = thick
	t.material_override = _tracer_mat
	t.a = from
	t.dir = v / dist
	t.total = dist
	t.speed = BULLET_SPEED
	parent.add_child(t)


# ───────────────────────────── muzzle flash ─────────────────────────────

static var _tex_star: ImageTexture
static var _tex_flame: ImageTexture
static var _tex_glow: ImageTexture
static var _tex_smoke_mat: StandardMaterial3D


## Small radial burst (cross of short spikes) seen straight on: the primary flash that escapes sideways through the A2 birdcage slots.
static func _star_texture() -> ImageTexture:
	if _tex_star != null:
		return _tex_star
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var u := (float(x) + 0.5) / float(size) * 2.0 - 1.0
			var v := (float(y) + 0.5) / float(size) * 2.0 - 1.0
			var r := sqrt(u * u + v * v)
			var ang := atan2(v, u)
			var spikes := pow(absf(cos(ang * 2.5)), 12.0) * exp(-r * 3.2) * 0.9
			var core := exp(-r * r * 22.0)
			var a := clampf(core + spikes, 0.0, 1.0) * clampf((1.0 - r) * 4.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.8, 0.45, a))
	_tex_star = ImageTexture.create_from_image(img)
	return _tex_star


## Soft round glow (no spikes).
static func _glow_texture() -> ImageTexture:
	if _tex_glow != null:
		return _tex_glow
	var size := 48
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var u := (float(x) + 0.5) / float(size) * 2.0 - 1.0
			var v := (float(y) + 0.5) / float(size) * 2.0 - 1.0
			var r := sqrt(u * u + v * v)
			var a := clampf(exp(-r * r * 5.0) * (1.0 - r), 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	_tex_glow = ImageTexture.create_from_image(img)
	return _tex_glow


## Rifle "secondary flash": a ragged teardrop of flame streaming forward from the muzzle. u = 0 at the muzzle, 1 at the tip.
## White-hot core -> orange -> dark red at the ragged edge/tip (colour is in the texture; additive blending).
static func _flame_texture() -> ImageTexture:
	if _tex_flame != null:
		return _tex_flame
	var w := 128
	var h := 64
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			var u := float(x) / float(w - 1)
			var v := (float(y) / float(h - 1)) * 2.0 - 1.0
			var width := 0.16 + 0.84 * pow(sin(PI * pow(u, 0.55)), 0.85)
			width *= 1.0 + 0.20 * sin(u * 31.0 + 1.3) + 0.12 * sin(u * 57.0 + 0.4) + 0.08 * sin(u * 97.0)
			var inside := 1.0 - absf(v) / maxf(width, 0.001)
			if inside <= 0.0 or u >= 1.0:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
				continue
			var a := pow(inside, 0.65) * pow(1.0 - u, 0.75)
			var core := pow(inside, 2.6) * pow(1.0 - u, 0.9)
			img.set_pixel(x, y, Color(1.0, 0.42 + 0.55 * core, 0.08 + 0.7 * core * core, clampf(a * 1.25, 0.0, 1.0)))
	_tex_flame = ImageTexture.create_from_image(img)
	return _tex_flame


## Persistent muzzle flash (hidden; WeaponArmIK moves it to the muzzle each frame while visible). Local -Z = barrel direction.
##  - ragged flame plume along the barrel (3 crossed quads, so it reads from any camera angle)
##  - small sideways burst at the muzzle (birdcage slots) + a soft hot glow
##  - an orange point light
static func make_muzzle_flash() -> Node3D:
	var n := Node3D.new()
	n.name = "MuzzleFlash"
	n.top_level = true
	n.visible = false
	var mf := StandardMaterial3D.new()
	mf.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mf.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mf.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mf.cull_mode = BaseMaterial3D.CULL_DISABLED
	mf.albedo_texture = _flame_texture()
	for k in 3:
		var f := MeshInstance3D.new()
		var fq := QuadMesh.new()
		fq.size = Vector2(0.52, 0.26) # long side (X) becomes the barrel direction after the 90 degree turn
		f.mesh = fq
		f.material_override = mf
		f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		f.transform = Transform3D(Basis(Vector3(0.0, 0.0, 1.0), PI / 3.0 * float(k)) * Basis(Vector3(0.0, 1.0, 0.0), PI * 0.5), Vector3(0.0, 0.0, -0.26))
		n.add_child(f)
	var ms := StandardMaterial3D.new()
	ms.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ms.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ms.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ms.cull_mode = BaseMaterial3D.CULL_DISABLED
	ms.albedo_texture = _star_texture()
	var burst := MeshInstance3D.new()
	var bq := QuadMesh.new()
	bq.size = Vector2.ONE * 0.2
	burst.mesh = bq
	burst.material_override = ms
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.position = Vector3(0.0, 0.0, -0.03)
	n.add_child(burst)
	var mg := StandardMaterial3D.new()
	mg.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mg.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mg.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mg.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mg.billboard_keep_scale = true
	mg.albedo_texture = _glow_texture()
	mg.albedo_color = Color(1.0, 0.6, 0.25, 1.0)
	var glow := MeshInstance3D.new()
	var gq := QuadMesh.new()
	gq.size = Vector2.ONE * 0.2
	glow.mesh = gq
	glow.material_override = mg
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glow.position = Vector3(0.0, 0.0, -0.05)
	n.add_child(glow)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.7, 0.38)
	l.light_energy = 3.0
	l.omni_range = 1.3   # نفس السطوع، مدى أقصر (كان 6.0 ثم 2.5)
	l.omni_attenuation = 2.2   # سقوط أسرع: الأشياء بجانب الفوهة بالكاد تتأثر
	l.shadow_enabled = false
	l.position = Vector3(0.0, 0.0, -0.15)
	n.add_child(l)
	return n


## A thin wisp of grey gunsmoke drifting forward from the muzzle after a shot.
static func muzzle_smoke(parent: Node, pos: Vector3, dir: Vector3) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	if _tex_smoke_mat == null:
		_tex_smoke_mat = StandardMaterial3D.new()
		_tex_smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_tex_smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_tex_smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_tex_smoke_mat.vertex_color_use_as_albedo = true
		_tex_smoke_mat.albedo_texture = _glow_texture()
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 3
	p.lifetime = 0.8
	p.explosiveness = 1.0
	p.direction = dir
	p.spread = 14.0
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 1.4
	p.gravity = Vector3(0.0, 0.35, 0.0)
	p.damping_min = 1.2
	p.damping_max = 2.0
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.2
	var qm := QuadMesh.new()
	qm.size = Vector2.ONE * 0.16
	qm.material = _tex_smoke_mat
	p.mesh = qm
	p.color = Color(0.82, 0.82, 0.8, 0.30)
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	parent.get_tree().create_timer(1.4).timeout.connect(p.queue_free)


static var _shell_mesh: CylinderMesh
static var _shell_mat: StandardMaterial3D


## Ejected brass: a tiny cylinder on a ballistic arc (tween, no physics body = FPS-safe), spins, fades out and frees itself.
static func eject_shell(parent: Node, pos: Vector3, right: Vector3, up: Vector3) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	if _shell_mesh == null:
		_shell_mesh = CylinderMesh.new()
		_shell_mesh.top_radius = 0.0045
		_shell_mesh.bottom_radius = 0.0045
		_shell_mesh.height = 0.019
		_shell_mesh.radial_segments = 6
		_shell_mat = StandardMaterial3D.new()
		_shell_mat.albedo_color = Color(0.85, 0.66, 0.25)
		_shell_mat.metallic = 0.9
		_shell_mat.roughness = 0.35
		_shell_mesh.material = _shell_mat
	var m := MeshInstance3D.new()
	m.mesh = _shell_mesh
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	m.global_position = pos
	var v := right.normalized() * randf_range(1.6, 2.4) + up.normalized() * randf_range(1.2, 1.9) + Vector3(randf_range(-0.2, 0.2), 0.0, randf_range(-0.2, 0.2))
	var spin := Vector3(randf_range(-18.0, 18.0), randf_range(-18.0, 18.0), randf_range(-18.0, 18.0))
	var tw := m.create_tween()
	var step := func(t: float) -> void:
		if is_instance_valid(m):
			m.global_position = pos + v * t + Vector3(0.0, -4.9 * t * t, 0.0)
			m.rotation = spin * t
	tw.tween_method(step, 0.0, 0.5, 0.5)
	tw.tween_callback(_shell_tink.bind(m))   # about when it reaches the ground: the little "tink"
	tw.tween_method(step, 0.5, 0.8, 0.3)
	tw.tween_callback(m.queue_free)


static var _tink_last: int = 0


## The casing's own sound, from where it is. At most one every 60 ms and only near the camera (a burst of shots is not a pile of voices).
static func _shell_tink(m: Node3D) -> void:
	if m == null or not is_instance_valid(m) or not m.is_inside_tree():
		return
	var now: int = Time.get_ticks_msec()
	if now - _tink_last < 60:
		return
	var cam := m.get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_to(m.global_position) > 25.0:
		return
	_tink_last = now
	var p := AudioStreamPlayer3D.new()
	p.stream = ExtraSfx.tink()
	p.unit_size = 2.5
	p.max_distance = 25.0
	p.volume_db = randf_range(-20.0, -15.0)
	p.pitch_scale = randf_range(0.85, 1.2)
	p.bus = &"SFX" if AudioServer.get_bus_index("SFX") != -1 else &"Master"
	m.get_parent().add_child(p)
	p.global_position = m.global_position
	p.finished.connect(p.queue_free)
	p.play()


static func _new_flash() -> Node3D:
	if _flash_mat == null:
		_flash_mat = StandardMaterial3D.new()
		_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_flash_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		_flash_mat.albedo_texture = _puff_texture()
		_flash_mat.albedo_color = Color(1.0, 0.85, 0.5, 1.0)
		_flash_quad = QuadMesh.new()
		_flash_quad.size = Vector2.ONE
	var n := Node3D.new()
	var q := MeshInstance3D.new()
	q.name = "Q"
	q.mesh = _flash_quad
	q.material_override = _flash_mat
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(q)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.8, 0.5)
	l.light_energy = 2.2
	l.omni_range = 1.3   # نفس السطوع، مدى أقصر (كان 6.0 ثم 2.5)
	l.omni_attenuation = 2.2   # سقوط أسرع: الأشياء بجانب الفوهة بالكاد تتأثر
	l.shadow_enabled = false
	n.add_child(l)
	return n


## The flash node is recycled (taken from a small pool, put back 45 ms later) instead of being built and freed on every shot.
static func muzzle_flash(parent: Node, pos: Vector3) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var n: Node3D = null
	while not _flash_pool.is_empty() and n == null:
		var c = _flash_pool.pop_back()
		if is_instance_valid(c):
			n = c
	if n == null:
		n = _new_flash()
	parent.add_child(n)
	n.global_position = pos
	(n.get_node("Q") as Node3D).scale = Vector3.ONE * randf_range(0.20, 0.30)
	parent.get_tree().create_timer(0.045).timeout.connect(func() -> void:
		if is_instance_valid(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			if _flash_pool.size() < 6:
				_flash_pool.append(n)
			else:
				n.queue_free())


# ───────────────────────────── smoke / blood / marks ─────────────────────────────

## ── Shared resources: one material / mesh / curve per kind instead of new ones for every hit (less CPU, no GPU uploads) ──
static var _puff_mat: StandardMaterial3D
static var _puff_curve: Curve
static var _puff_quads: Dictionary = {}     # size -> QuadMesh
static var _puff_ramps: Dictionary = {}     # color -> Gradient
static var _mark_mat: StandardMaterial3D
static var _mark_quad: QuadMesh
static var _unit_box: BoxMesh
static var _flash_quad: QuadMesh
static var _flash_pool: Array = []          # recycled muzzle-flash nodes (no create / free per shot)


static func unit_box() -> BoxMesh:
	if _unit_box == null:
		_unit_box = BoxMesh.new()
		_unit_box.size = Vector3.ONE
	return _unit_box


static func _puff(parent: Node, pos: Vector3, normal: Vector3, color: Color, count: int, life: float, grav_y: float, speed: float, size: float) -> void:
	if _puff_mat == null:
		_puff_mat = StandardMaterial3D.new()
		_puff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_puff_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		_puff_mat.billboard_keep_scale = true
		_puff_mat.vertex_color_use_as_albedo = true
		_puff_mat.albedo_texture = _puff_texture()
		_puff_curve = Curve.new()
		_puff_curve.add_point(Vector2(0.0, 0.45))
		_puff_curve.add_point(Vector2(1.0, 1.5))
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = count
	p.lifetime = life
	p.explosiveness = 1.0
	p.direction = normal
	p.spread = 45.0
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0.0, grav_y, 0.0)
	p.damping_min = 1.5
	p.damping_max = 3.0
	p.scale_amount_curve = _puff_curve
	var ramp: Gradient = _puff_ramps.get(color)
	if ramp == null:
		ramp = Gradient.new()
		ramp.set_color(0, color)
		ramp.set_color(1, Color(color.r, color.g, color.b, 0.0))
		_puff_ramps[color] = ramp
	p.color_ramp = ramp
	var qk: float = snappedf(size, 0.001)
	var quad: QuadMesh = _puff_quads.get(qk)
	if quad == null:
		quad = QuadMesh.new()
		quad.size = Vector2.ONE * size
		quad.material = _puff_mat
		_puff_quads[qk] = quad
	p.mesh = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	parent.get_tree().create_timer(life + 0.3).timeout.connect(p.queue_free)


## White smoke puff + a bullet mark stuck on the surface.
## `collider` = what the bullet hit. The shooter knows it; for the other players (network) it is null and is found again with a
## tiny ray at the impact point, so everybody hears the same material: car body / metal / any other hard surface.
## True when the collider is part of a car (the player's car: group "cars" on the parent; traffic cars: group "traffic_cars" on the body itself).
static func is_car(collider: Object) -> bool:
	var n := collider as Node
	while n != null:
		if n.is_in_group("cars") or n.is_in_group("traffic_cars"):
			return true
		n = n.get_parent()
	return false


## Round change (FPS map): all bullet marks disappear at once.
static func clear_marks() -> void:
	for m in _marks:
		if is_instance_valid(m):
			m.queue_free()
	_marks.clear()


static func impact(parent: Node, pos: Vector3, normal: Vector3, collider: Object = null) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var n := normal.normalized() if normal.length() > 0.1 else Vector3.UP
	if collider == null:
		var p3 := parent as Node3D
		if p3 != null:
			var q := PhysicsRayQueryParameters3D.create(pos + n * 0.25, pos - n * 0.25, 1)
			var r: Dictionary = p3.get_world_3d().direct_space_state.intersect_ray(q)
			if not r.is_empty():
				collider = r.get("collider") as Object
	if is_car(collider):
		# car body: only the sound, a bullet mark and a few tiny sparks right at the hit point (no smoke / dust)
		_mark(parent, pos, n)
		GameSfx.play_at(parent, "impact_car", pos)
		CollisionSparks.burst(parent, pos + n * 0.01, n, 0.3, true)
		return
	_puff(parent, pos + n * 0.03, n, Color(1.0, 1.0, 1.0, 0.6), 7, 0.75, 0.3, 1.5, 0.28)
	_mark(parent, pos, n)


static func blood(parent: Node, pos: Vector3, dir: Vector3) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var n := -dir.normalized() if dir.length() > 0.1 else Vector3.UP
	_puff(parent, pos, n, Color(0.62, 0.02, 0.03, 0.9), 9, 0.55, -2.5, 2.2, 0.10)


static func _mark(parent: Node, pos: Vector3, n: Vector3) -> void:
	if _mark_mat == null:
		_mark_mat = StandardMaterial3D.new()
		_mark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mark_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mark_mat.albedo_texture = _mark_texture()
		_mark_quad = QuadMesh.new()
		_mark_quad.size = Vector2.ONE * 0.11
		_mark_quad.material = _mark_mat
	var mi := MeshInstance3D.new()
	mi.mesh = _mark_quad
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_to_group("round_fx")
	parent.add_child(mi)
	# QuadMesh faces +Z: turn that axis onto the surface normal, then roll randomly.
	var up := Vector3.UP if absf(n.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	var b := Basis.looking_at(-n, up) * Basis(Vector3.BACK, randf() * TAU)
	mi.global_transform = Transform3D(b, pos + n * 0.012)
	_marks.append(mi)
	while _marks.size() > MAX_MARKS:
		var old = _marks.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	var tw := mi.create_tween()
	tw.tween_interval(MARK_LIFE)
	tw.tween_property(mi, "transparency", 1.0, 3.0)   # per-instance fade: the material is shared by all marks
	tw.tween_callback(mi.queue_free)
