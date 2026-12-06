class_name CarMirrorCams
extends Node3D
## كاميرات المرايات (القسم 2): لكل مرآة SubViewport صغير + Camera3D توضع على سطح المرآة وتنظر في اتجاه الانعكاس الحقيقي
## (اتجاه من عين السائق إلى المرآة، منعكساً عن سطحها). الصورة بدون قلب؛ القلب الأفقي (شكل المرآة) يتم في القسم 3.
## ما فيه انعكاس حقيقي: الكاميرا ترسم المشهد مرة صغيرة (مثل شاشة)، والـ SubViewport يستخدم نفس عالم اللعبة بدون نسخ.
##
## الأداء: دقة صغيرة (ارتفاع 144)، بدون MSAA / TAA / ظلال إضافية، مرآة وحدة تتحدث في كل فريم (كل مرآة 30 فريم/ثانية على 60)،
## وكل شيء متوقف حتى تستدعي set_active(true) (القسم 5 يستدعيها فقط لسيارة اللاعب).
##
## الاستخدام:
##   var cams := CarMirrorCams.attach(self, mirrors, eye)   # mirrors من CarMirrors.resolve، eye = p_eye أو CarMirrorCams.eye_for(_prof)
##   cams.set_active(true)
##   cams.textures["L"] / cams.textures["R"]   # ViewportTexture لكل مرآة (القسم 3 يعرضها)
## سطح الشاشة (القسم 3) لازم يكون على طبقة الرسم رقم 20 (SCREEN_LAYER_BIT) حتى لا تراه كاميرات المرايات.

const SCREEN_LAYER_BIT := 1 << 19   # طبقة الرسم 20: شاشات المرايات نفسها (مخفية عن كاميرات المرايات)
const VP_HEIGHT := 144              # بكسل
const VP_MIN_W := 96
const VP_MAX_W := 320
const FOV := 38.0                   # درجة (رأسي)
const NEAR := 0.12
const FAR := 80.0 
const UPDATE_EVERY := 3             # كل كم فريم تتحدث كل مرآة (مع تبديل بين المرايات)
const CAM_FORWARD := 0.01           # م: الكاميرا تبعد هذا عن سطح الزجاج للخارج

var car: Node3D
var textures: Dictionary = {}       # "L"/"R" -> ViewportTexture
var _cams: Array = []               # {"vp": SubViewport, "cam": Camera3D, "xf": Transform3D (car-local)}
var _active := false
var _enabled: Dictionary = {}       # "L"/"R" -> bool: false = ما أحد ينظر لهذي المرآة، ما ترسم


static func attach(p_car: Node3D, mirrors: Array, eye: Vector3) -> CarMirrorCams:
	var c := CarMirrorCams.new()
	c.name = "MirrorCams"
	p_car.add_child(c)
	c.setup(p_car, mirrors, eye)
	return c


## نقطة عين السائق بفضاء السيارة من بروفايل السيارة (نفس طريقة CarCamera: eye إذا موجودة، وإلا الورك + 0.64 م)
static func eye_for(prof: Dictionary) -> Vector3:
	if prof.has("eye"):
		return prof["eye"]
	if prof.has("hips"):
		return Vector3(prof["hips"]) + Vector3(0.0, 0.64, 0.0)
	return Vector3(0.4, 1.2, 0.0)


func setup(p_car: Node3D, mirrors: Array, eye: Vector3) -> void:
	car = p_car
	for m in mirrors:
		_add(m, eye)
	set_process(false)


func _add(m: Dictionary, eye: Vector3) -> void:
	var id := String(m["id"])
	var size: Vector2 = m["size"]
	var w := clampi(roundi(VP_HEIGHT * size.x / maxf(size.y, 0.01)), VP_MIN_W, VP_MAX_W)   # نفس نسبة المرآة
	var vp := SubViewport.new()
	vp.name = "MirrorVP_" + id
	vp.size = Vector2i(w, VP_HEIGHT)
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	vp.audio_listener_enable_3d = false
	vp.gui_disable_input = true
	vp.positional_shadow_atlas_size = 0
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	var cam := Camera3D.new()
	cam.name = "MirrorCam_" + id
	cam.fov = FOV
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.near = NEAR
	cam.far = FAR
	cam.cull_mask = 0xFFFFF & ~SCREEN_LAYER_BIT
	cam.current = true
	vp.add_child(cam)
	var c: Vector3 = m["center"]
	var n: Vector3 = m["normal"]
	var look := (c - eye).normalized().bounce(n)   # الاتجاه بعد الانعكاس عن سطح الزجاج
	look = m.get("look", look)   # مرايا المجسم: اتجاه ثابت للخلف (وجهها المايل يوجه الانعكاس للسماء أحياناً)
	var xf := Transform3D(Basis.looking_at(look, Vector3.UP), c + n * CAM_FORWARD)
	cam.transform = xf   # المكان الحقيقي يُضبط كل تحديث في _process
	# الكاميرا تمشي مع نود المرآة نفسها (السيارة تتمايل والمرآة معها)، مو مع جذر السيارة
	var host := m.get("node") as Node3D
	var rel := Transform3D.IDENTITY
	if host != null and is_instance_valid(host) and host.is_inside_tree() and car.is_inside_tree() and host.global_transform.basis.determinant() > 0.0:
		rel = _ortho(host.global_transform).affine_inverse() * (_ortho(car.global_transform) * xf)
	else:
		host = null
	_enabled[id] = true
	_cams.append({"id": id, "vp": vp, "cam": cam, "xf": xf, "host": host, "rel": rel})
	textures[id] = vp.get_texture()


func set_active(on: bool) -> void:
	_active = on
	set_process(on)
	if not on:
		for e in _cams:
			(e["vp"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED


## القسم 6: تشغيل / إيقاف مرآة وحدة (الشاشة تحدد هل اللاعب ينظر لها). الإيقاف يبقي آخر صورة على الشاشة بدون أي رسم.
func set_mirror_enabled(id: String, on: bool) -> void:
	_enabled[id] = on
	if not on:
		for e in _cams:
			if String(e["id"]) == id:
				(e["vp"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED


func is_active() -> bool:
	return _active


func _process(_delta: float) -> void:
	if car == null or not car.is_inside_tree():
		return
	var base := car.global_transform
	base.basis = base.basis.orthonormalized()   # بدون سكيل: الكاميرا ما تتمدد
	var f := Engine.get_process_frames()
	for i in _cams.size():
		if (f + i) % UPDATE_EVERY != 0:
			continue
		var e: Dictionary = _cams[i]
		if not bool(_enabled.get(String(e["id"]), true)):
			continue
		var host := e["host"] as Node3D
		if host != null and is_instance_valid(host) and host.is_inside_tree():
			(e["cam"] as Camera3D).global_transform = _ortho(host.global_transform) * (e["rel"] as Transform3D)
		else:
			(e["cam"] as Camera3D).global_transform = base * (e["xf"] as Transform3D)
		(e["vp"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE


static func _ortho(t: Transform3D) -> Transform3D:
	t.basis = t.basis.orthonormalized()   # بدون سكيل
	return t
