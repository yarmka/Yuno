class_name PoliceWreckFx
extends RefCounted
## The fire of an exploded police car: big flames + black smoke + a flickering light, the same look as the player's wreck (CarDamage._start_fire).
## The fire node is a child of the car, so it goes away with it. Flames stop after FIRE_S, the smoke goes on until the car is removed.

const ExplosionFxS = preload("res://weapons/ExplosionFx.gd")
const FIRE_S := 40.0


static func start(car: Node3D, top: float, front_z: float) -> void:
	if car == null or not car.is_inside_tree():
		return
	var fire := Node3D.new()
	fire.name = "WreckFire"
	fire.position = Vector3(0.0, top * 0.9, front_z * 0.45)
	car.add_child(fire)
	var flame := ExplosionFxS._ramp([[0.0, Color(1.0, 0.97, 0.78, 0.95)], [0.22, Color(1.0, 0.68, 0.18, 0.9)], [0.55, Color(0.92, 0.28, 0.05, 0.6)], [1.0, Color(0.22, 0.04, 0.01, 0.0)]])
	var smoke := ExplosionFxS._ramp([[0.0, Color(0.12, 0.11, 0.10, 0.7)], [0.5, Color(0.22, 0.21, 0.21, 0.5)], [1.0, Color(0.4, 0.4, 0.4, 0.0)]])
	var f := _loop(fire, Vector2(0.9, 0.4), flame, 26, 0.8, 0.8, 2.4, 0.6, true, 1.1)
	_loop(fire, Vector2(0.8, 3.0), smoke, 22, 4.0, 1.5, 3.5, 1.0, false, 1.6)
	var embers: CPUParticles3D = ExplosionFxS.make_embers(fire, 0.9) if _fx_on(car) else null
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.55, 0.2)
	light.omni_range = 9.0
	light.position = Vector3(0.0, 0.5, 0.0)
	light.shadow_enabled = false
	fire.add_child(light)
	var tick := Timer.new()   # flicker
	tick.wait_time = 0.06
	tick.autostart = true
	fire.add_child(tick)
	tick.timeout.connect(func() -> void:
		if is_instance_valid(light):
			light.light_energy = randf_range(3.0, 7.0)
			light.omni_range = randf_range(8.0, 11.0))
	var stop := Timer.new()   # inside the fire node: freed with the car, so it never calls a lambda whose captures are gone
	stop.one_shot = true
	stop.wait_time = FIRE_S
	stop.autostart = true
	fire.add_child(stop)
	stop.timeout.connect(func() -> void:
		if is_instance_valid(f):
			f.emitting = false
		if is_instance_valid(embers):
			embers.emitting = false
		if is_instance_valid(light):
			light.queue_free()
		if is_instance_valid(tick):
			tick.queue_free())


## a small smoke (+ a little flame) trail on a flying / lying piece (hood, trunk); it goes away with the piece
static func trail(piece: Node3D) -> void:
	var smoke := ExplosionFxS._ramp([[0.0, Color(0.12, 0.11, 0.10, 0.6)], [1.0, Color(0.4, 0.4, 0.4, 0.0)]])
	var flame := ExplosionFxS._ramp([[0.0, Color(1.0, 0.8, 0.4, 0.9)], [1.0, Color(0.5, 0.1, 0.02, 0.0)]])
	_loop(piece, Vector2(0.4, 1.4), smoke, 8, 2.5, 0.5, 1.0, 0.5, false, 0.25)
	_loop(piece, Vector2(0.4, 0.15), flame, 6, 0.7, 0.4, 0.9, 0.5, true, 0.2)


static func _loop(parent: Node3D, sc: Vector2, ramp: Gradient, count: int, life: float, vmin: float, vmax: float, spread_k: float, add: bool, radius: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = count
	p.lifetime = life
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = 25.0 * spread_k
	p.initial_velocity_min = vmin * 0.5
	p.initial_velocity_max = vmax * 0.6
	p.gravity = Vector3(0.0 if add else 0.7, 1.0 if not add else 2.0, 0.0 if add else 0.25)   # the smoke leans with the wind
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius
	p.randomness = 0.7
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, sc.x))
	curve.add_point(Vector2(1.0, sc.y))
	p.scale_amount_curve = curve
	p.angle_min = -14.0 if add else -180.0   # flames stay upright (a tongue), smoke tumbles
	p.angle_max = 14.0 if add else 180.0
	p.color_ramp = ramp
	var quad := QuadMesh.new()
	quad.size = Vector2(1.1, 1.65) if add else Vector2.ONE * 2.2
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if add:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = ExplosionFxS._flame_texture() if add else ExplosionFxS._blob_texture()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.particles_anim_h_frames = 1
	m.particles_anim_v_frames = 1
	m.particles_anim_loop = false
	quad.material = m
	p.mesh = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.emitting = true
	return p


## embers / sparks only on medium + high "sky_fx" (graphics settings)
static func _fx_on(car: Node) -> bool:
	return int(load("res://ui/GameSettings.gd").call("get_value", "sky_fx")) >= 1
