extends RefCounted
class_name CollisionSparks
## Realistic sparks where a car hits something / a bullet hits a car body: thin glowing streaks (stretched along
## their motion, soft round falloff, no square quads) plus a very short faint light flash.
## CollisionSparks.burst(parent, world_pos, surface_normal, strength 0..1, bullet)

static var _mat: StandardMaterial3D
static var _tex: GradientTexture2D
static var _last_ms: int = -10000
static var _pool: Array = []     # recycled emitters (each with its light): no node creation / freeing per hit
const POOL_MAX := 8


static func _make_tex() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 32
	t.height = 32
	return t


static func burst(parent: Node, pos: Vector3, normal: Vector3, strength: float, bullet: bool = false) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var now := Time.get_ticks_msec()
	if now - _last_ms < (45 if bullet else 80):
		return
	_last_ms = now
	var s := clampf(strength, 0.2, 1.0)
	if _mat == null:
		_tex = _make_tex()
		_mat = StandardMaterial3D.new()
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_mat.vertex_color_use_as_albedo = true
		_mat.albedo_texture = _tex
		_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_mat.billboard_keep_scale = true
		_mat.disable_receive_shadows = true
	var n := normal.normalized() if normal.length() > 0.1 else Vector3.UP
	var p: CPUParticles3D = null
	for c in _pool:
		if is_instance_valid(c) and not c.emitting and c.get_parent() == parent:
			p = c
			break
	var fresh := p == null
	if fresh:
		p = _make_emitter()
		parent.add_child(p)
		if _pool.size() < POOL_MAX:
			_pool.append(p)
		else:
			parent.get_tree().create_timer(0.6).timeout.connect(p.queue_free)
	if bullet:
		p.amount = 6
		p.lifetime = 0.22
		p.initial_velocity_min = 0.8
		p.initial_velocity_max = 2.2
		p.spread = 35.0
	else:
		p.amount = int(lerpf(10.0, 22.0, s))
		p.lifetime = 0.45
		p.initial_velocity_min = 2.0 + 2.0 * s
		p.initial_velocity_max = 4.0 + 5.0 * s
		p.spread = 50.0
	p.direction = n
	(p.mesh as QuadMesh).size = Vector2(0.008, 0.04 if bullet else 0.11)
	p.global_position = pos
	p.restart()
	p.emitting = true
	var l := p.get_node("Glow") as OmniLight3D     # faint warm glow, fades out fast
	l.light_energy = (0.25 if bullet else 0.9) * s
	l.omni_range = 1.0 if bullet else 2.5
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, 0.12 if bullet else 0.25)


static func _make_emitter() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.explosiveness = 1.0
	p.randomness = 0.6
	p.gravity = Vector3(0.0, -9.8, 0.0)
	p.damping_min = 1.0
	p.damping_max = 3.0
	p.particle_flag_align_y = true            # streak follows the direction of travel
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.0
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.92, 0.65, 1.0))
	ramp.add_point(0.4, Color(1.0, 0.55, 0.15, 0.8))
	ramp.set_color(ramp.get_point_count() - 1, Color(0.7, 0.15, 0.0, 0.0))
	p.color_ramp = ramp
	var curve := Curve.new()                  # shrinks while it cools down
	curve.add_point(Vector2(0.0, 1.0))
	curve.add_point(Vector2(1.0, 0.2))
	p.scale_amount_curve = curve
	var q := QuadMesh.new()                   # thin streak, not a square
	q.material = _mat
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var l := OmniLight3D.new()
	l.name = "Glow"
	l.light_color = Color(1.0, 0.65, 0.3)
	l.light_energy = 0.0
	l.shadow_enabled = false
	p.add_child(l)
	return p
