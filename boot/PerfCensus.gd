class_name PerfCensus
extends RefCounted
## Resource census. Walks the WHOLE scene tree (a few ms per frame, spread over many frames, so it never causes a hitch itself) and
## counts everything that costs something, per script, per subsystem (main node / map part) and per node class. GameMonitor starts it when the
## game lags and writes the finished report into the log ("[PERF REPORT]").
##
## What is EXACT (real numbers): the engine's own timings (process / physics / render CPU / render GPU), draw calls, primitives, physics
## objects, memory, node and resource counts, and every GameMonitor.t0()/t1() scope timer (real microseconds per function).
## What is an ESTIMATE (marked "~"): the split of the engine's process / render time between scripts and subsystems. Godot cannot tell the time
## of one node in a running game, so the measured total is shared out by weights (a node that runs script code every frame, a visible skeleton,
## a shadow light, a particle...). The COUNTS next to every estimate are exact, so a suspect is always backed by numbers.

const STEP_USEC: int = 3000          # at most 3 ms of walking per frame
const MIN_NODES: int = 150           # but at least this many nodes per frame
const TOP_SCRIPTS: int = 14
const TOP_SUBS: int = 12
const TOP_CLASSES: int = 10
const TOP_TEX: int = 8
const TOP_AUDIO: int = 5

# weights of the estimate (relative units; only the ratios matter)
const W_PROC: float = 1.0            # a node with _process running
const W_PHYS: float = 1.5            # a node with _physics_process running
const W_ANIM_TREE: float = 25.0      # an active AnimationTree
const W_ANIM_PLAYER: float = 6.0     # a playing AnimationPlayer
const W_SKEL: float = 4.0            # a visible skeleton + W_BONE per bone
const W_BONE: float = 0.25
const W_CPU_PART: float = 0.2        # per particle of a CPUParticles3D (they are simulated on the CPU)
const W_RAY: float = 3.0
const W_RIGID: float = 8.0           # an awake RigidBody3D
const W_CHAR: float = 4.0
const R_SURF: float = 1.0            # render: a visible mesh surface (a draw call candidate)
const R_LIGHT: float = 2.0
const R_SHADOW_LIGHT: float = 25.0   # a light that renders a shadow map (the scene is drawn again for it)
const R_PART: float = 3.0            # a particle system
const R_PART_AMT: float = 0.01
const R_DECAL: float = 3.0
const R_VIEWPORT: float = 80.0       # a SubViewport that renders every frame
const R_MULTI: float = 1.0
const R_MULTI_INST: float = 0.0005


class Tally:
	var n: int = 0
	var proc: int = 0
	var phys: int = 0
	var mesh: int = 0
	var surf: int = 0
	var cast: int = 0
	var lights: int = 0
	var shadow_lights: int = 0
	var parts: int = 0
	var part_amt: int = 0
	var cpu_parts: int = 0
	var skel: int = 0
	var bones: int = 0
	var anim_tree: int = 0
	var anim_player: int = 0
	var bodies: int = 0
	var rigid_awake: int = 0
	var chars: int = 0
	var rays: int = 0
	var audio: int = 0
	var decals: int = 0
	var multi: int = 0
	var multi_inst: int = 0
	var viewports: int = 0
	var cpu_w: float = 0.0
	var ren_w: float = 0.0
	var top_script: Dictionary = {}   # script path -> nodes (to name the main script of a subsystem)


class ScriptTally:
	var n: int = 0
	var proc: int = 0
	var phys: int = 0
	var w: float = 0.0
	var cls: String = ""
	var scr: Script = null


var running: bool = false
var reason: String = ""

var _stack: Array = []
var _total: int = 0
var _cls: Dictionary = {}
var _scr: Dictionary = {}
var _sub: Dictionary = {}
var _all: Tally = Tally.new()
var _tex: Dictionary = {}
var _mats: Dictionary = {}
var _audio: Dictionary = {}
var _scene: Node = null
var _start_ms: int = 0
var _start_frame: int = 0


func start(tree: SceneTree, why: String) -> void:
	if running:
		return
	running = true
	reason = why
	_total = 0
	_cls.clear()
	_scr.clear()
	_sub.clear()
	_all = Tally.new()
	_tex.clear()
	_mats.clear()
	_audio.clear()
	_scene = tree.current_scene
	_stack = [[tree.root, "root", 0]]
	_start_ms = Time.get_ticks_msec()
	_start_frame = Engine.get_process_frames()


## Walks for a few ms; returns "" while it is still walking and the finished report when the whole tree has been seen.
func step(tree: SceneTree) -> String:
	if not running:
		return ""
	var t0: int = Time.get_ticks_usec()
	var done: int = 0
	while not _stack.is_empty():
		var e: Array = _stack.pop_back()
		if not is_instance_valid(e[0]):   # a node freed while the walk was spread over frames: casting it would raise "Trying to cast a freed object"
			continue
		var n: Node = e[0] as Node
		if n == null:
			continue
		var key: String = e[1]
		var depth: int = e[2]
		_visit(n, key)
		var ck: String = key
		for c in n.get_children():
			if depth == 0:
				ck = String(c.name)
			elif depth == 1 and n == _scene:
				ck = "%s/%s" % [String(n.name), String(c.name)]
			else:
				ck = key
			_stack.append([c, ck, depth + 1])
		done += 1
		if done >= MIN_NODES and Time.get_ticks_usec() - t0 > STEP_USEC:
			break
	if _stack.is_empty():
		running = false
		return _report(tree)
	return ""


func _tally(key: String) -> Tally:
	var t: Tally = _sub.get(key) as Tally
	if t == null:
		t = Tally.new()
		_sub[key] = t
	return t


func _visit(n: Node, key: String) -> void:
	_total += 1
	var cls: String = n.get_class()
	_cls[cls] = int(_cls.get(cls, 0)) + 1
	var s: Tally = _tally(key)
	var a: Tally = _all
	s.n += 1
	a.n += 1
	var live: bool = n.can_process()
	var proc: bool = live and n.is_processing()
	var phys: bool = live and n.is_physics_processing()
	var cw: float = 0.0
	var rw: float = 0.0
	if proc:
		s.proc += 1
		a.proc += 1
		cw += W_PROC
	if phys:
		s.phys += 1
		a.phys += 1
		cw += W_PHYS
	# --- by node type -------------------------------------------------------------------------------------------
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.mesh != null and mi.is_visible_in_tree():
			var sc: int = mi.mesh.get_surface_count()
			s.mesh += 1
			a.mesh += 1
			s.surf += sc
			a.surf += sc
			rw += R_SURF * float(sc)
			if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				s.cast += 1
				a.cast += 1
			for i in sc:
				_note_material(mi.get_active_material(i))
	elif n is MultiMeshInstance3D:
		var mm := n as MultiMeshInstance3D
		if mm.multimesh != null and mm.is_visible_in_tree():
			var inst: int = mm.multimesh.visible_instance_count
			if inst < 0:
				inst = mm.multimesh.instance_count
			s.multi += 1
			a.multi += 1
			s.multi_inst += inst
			a.multi_inst += inst
			rw += R_MULTI + float(inst) * R_MULTI_INST
	elif n is Light3D:
		var l := n as Light3D
		if l.is_visible_in_tree() and l.light_energy > 0.0:
			s.lights += 1
			a.lights += 1
			rw += R_LIGHT
			if l.shadow_enabled:
				s.shadow_lights += 1
				a.shadow_lights += 1
				rw += R_SHADOW_LIGHT
	elif n is CPUParticles3D:
		var cp := n as CPUParticles3D
		if cp.emitting and cp.is_visible_in_tree():
			s.parts += 1
			a.parts += 1
			s.part_amt += cp.amount
			a.part_amt += cp.amount
			s.cpu_parts += cp.amount
			a.cpu_parts += cp.amount
			cw += float(cp.amount) * W_CPU_PART
			rw += R_PART + float(cp.amount) * R_PART_AMT
	elif n is GPUParticles3D:
		var gp := n as GPUParticles3D
		if gp.emitting and gp.is_visible_in_tree():
			s.parts += 1
			a.parts += 1
			s.part_amt += gp.amount
			a.part_amt += gp.amount
			rw += R_PART + float(gp.amount) * R_PART_AMT
	elif n is Skeleton3D:
		var sk := n as Skeleton3D
		if sk.is_visible_in_tree():
			var bc: int = sk.get_bone_count()
			s.skel += 1
			a.skel += 1
			s.bones += bc
			a.bones += bc
			cw += W_SKEL + float(bc) * W_BONE
	elif n is AnimationTree:
		if (n as AnimationTree).active:
			s.anim_tree += 1
			a.anim_tree += 1
			cw += W_ANIM_TREE
	elif n is AnimationPlayer:
		if (n as AnimationPlayer).is_playing():
			s.anim_player += 1
			a.anim_player += 1
			cw += W_ANIM_PLAYER
	elif n is Decal:
		if (n as Decal).is_visible_in_tree():
			s.decals += 1
			a.decals += 1
			rw += R_DECAL
	elif n is RayCast3D:
		if (n as RayCast3D).enabled:
			s.rays += 1
			a.rays += 1
			cw += W_RAY
	elif n is ShapeCast3D:
		if (n as ShapeCast3D).enabled:
			s.rays += 1
			a.rays += 1
			cw += W_RAY
	elif n is SubViewport:
		if (n as SubViewport).render_target_update_mode != SubViewport.UPDATE_DISABLED:
			s.viewports += 1
			a.viewports += 1
			rw += R_VIEWPORT
	elif n is AudioStreamPlayer or n is AudioStreamPlayer2D or n is AudioStreamPlayer3D:
		if bool(n.get("playing")):
			s.audio += 1
			a.audio += 1
			var st: Variant = n.get("stream")
			var sp: String = "(stream from code)"
			if st is Resource and (st as Resource).resource_path != "":
				sp = (st as Resource).resource_path
			_audio[sp] = int(_audio.get(sp, 0)) + 1
	if n is CollisionObject3D:
		s.bodies += 1
		a.bodies += 1
		if n is RigidBody3D and not (n as RigidBody3D).sleeping and not (n as RigidBody3D).freeze:
			s.rigid_awake += 1
			a.rigid_awake += 1
			cw += W_RIGID
		elif n is CharacterBody3D:
			s.chars += 1
			a.chars += 1
			cw += W_CHAR
	s.cpu_w += cw
	a.cpu_w += cw
	s.ren_w += rw
	a.ren_w += rw
	# --- by script ------------------------------------------------------------------------------------------------
	var scr: Script = n.get_script() as Script
	if scr != null:
		var path: String = scr.resource_path
		if path == "":
			path = "(script inside a scene: %s)" % cls
		var st2: ScriptTally = _scr.get(path) as ScriptTally
		if st2 == null:
			st2 = ScriptTally.new()
			st2.cls = cls
			st2.scr = scr
			_scr[path] = st2
		st2.n += 1
		if proc:
			st2.proc += 1
		if phys:
			st2.phys += 1
		st2.w += (W_PROC if proc else 0.0) + (W_PHYS if phys else 0.0)
		s.top_script[path] = int(s.top_script.get(path, 0)) + 1


func _note_material(m: Material) -> void:
	if m == null or not (m is BaseMaterial3D):
		return
	var id: int = m.get_instance_id()
	if _mats.has(id):
		return
	_mats[id] = true
	var b := m as BaseMaterial3D
	for tx in [b.albedo_texture, b.normal_texture, b.orm_texture, b.emission_texture, b.roughness_texture, b.metallic_texture]:
		var t: Texture2D = tx as Texture2D
		if t == null:
			continue
		var tid: int = t.get_instance_id()
		if _tex.has(tid):
			continue
		var w: int = t.get_width()
		var h: int = t.get_height()
		var bpp: float = 1.0 if t is CompressedTexture2D else 4.0   # compressed (ETC2 / BPTC ~ 1 byte per pixel) or raw RGBA8
		_tex[tid] = [t.resource_path if t.resource_path != "" else "(texture from code)", w, h, int(float(w * h) * bpp * 1.33)]


static func _doc(scr: Script) -> String:
	if scr == null:
		return ""
	var src: String = scr.source_code
	if src == "":
		return ""
	var out: Array = []
	for line in src.split("\n", false, 40):
		var l: String = line.strip_edges()
		if l.begins_with("##"):
			out.append(l.trim_prefix("##").strip_edges())
		elif l.begins_with("class_name") or l.begins_with("extends") or l == "":
			continue
		else:
			break
		if out.size() >= 2:
			break
	var d: String = " ".join(out)
	return d.substr(0, 170)


static func _ms(x: float) -> String:
	return "%.2f" % x


static func _mb(bytes: int) -> String:
	return "%.1f" % (float(bytes) / 1048576.0)


func _top(d: Dictionary, count: int) -> Array:
	var arr: Array = []
	for k in d:
		arr.append([float(d[k]), k])
	arr.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
	return arr.slice(0, count)


func _report(tree: SceneTree) -> String:
	var fps: int = int(Engine.get_frames_per_second())
	var frame_ms: float = 1000.0 / maxf(float(fps), 1.0)
	var proc_ms: float = float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0
	var phys_ms: float = float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0
	var nav_ms: float = float(Performance.get_monitor(Performance.TIME_NAVIGATION_PROCESS)) * 1000.0
	var vp: RID = tree.root.get_viewport_rid()
	var ren_cpu: float = float(RenderingServer.viewport_get_measured_render_time_cpu(vp))
	var ren_gpu: float = float(RenderingServer.viewport_get_measured_render_time_gpu(vp))
	var rest: float = maxf(frame_ms - proc_ms - phys_ms - nav_ms - ren_cpu, 0.0)
	var L: Array = []
	var walked_ms: int = Time.get_ticks_msec() - _start_ms
	L.append("[PERF REPORT] السبب: %s | المسح أخذ %d ms على %d إطار | %d عقدة" % [reason, walked_ms, Engine.get_process_frames() - _start_frame, _total])
	L.append("== القياس الحقيقي من المحرك (أرقام دقيقة) ==")
	L.append("الإطار=%s ms (fps=%d) | سكربتات process=%s | فيزياء=%s | navigation=%s | رسم CPU=%s | رسم GPU=%s | غير مفسَّر=%s ms" % [
		_ms(frame_ms), fps, _ms(proc_ms), _ms(phys_ms), _ms(nav_ms), _ms(ren_cpu), _ms(ren_gpu), _ms(rest)])
	var bound: String = "GPU (كرت الشاشة)" if ren_gpu > frame_ms * 0.8 else ("CPU: رسم" if ren_cpu > proc_ms + phys_ms else "CPU: سكربتات/فيزياء")
	L.append("القيد الأكبر على السرعة: %s" % bound)
	L.append("الرسم: objects=%d draw_calls=%d primitives=%d | فيزياء: active=%d pairs=%d islands=%d" % [
		int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)), int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)), int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)),
		int(Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS)), int(Performance.get_monitor(Performance.PHYSICS_3D_ISLAND_COUNT))])
	L.append("الذاكرة: RAM=%s MB | VRAM=%s MB (خامات %s + بفرات %s) | objects=%d resources=%d orphans=%d" % [
		_mb(OS.get_static_memory_usage()), _mb(int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))),
		_mb(int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))), _mb(int(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED))),
		int(Performance.get_monitor(Performance.OBJECT_COUNT)), int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))])
	var a: Tally = _all
	L.append("المجموع (عدّ دقيق): عقد=%d | سكربت process=%d physics=%d | مجسمات ظاهرة=%d (أسطح=%d، تُظلِّل=%d) | MultiMesh=%d (نسخ=%d) | أضواء=%d (بظل=%d) | جسيمات=%d نظام (%d جسيمة، منها CPU=%d) | هياكل ظاهرة=%d (عظام=%d) | AnimationTree فعّال=%d | AnimationPlayer يعمل=%d | أجسام تصادم=%d (RigidBody مستيقظ=%d، CharacterBody=%d) | أشعة فعّالة=%d | أصوات تعمل=%d | Decal=%d | SubViewport=%d" % [
		a.n, a.proc, a.phys, a.mesh, a.surf, a.cast, a.multi, a.multi_inst, a.lights, a.shadow_lights, a.parts, a.part_amt, a.cpu_parts,
		a.skel, a.bones, a.anim_tree, a.anim_player, a.bodies, a.rigid_awake, a.chars, a.rays, a.audio, a.decals, a.viewports])
	# --- real scope timers -------------------------------------------------------------------------------------------
	var sc: String = GameMonitor.scope_report(frame_ms)
	if sc != "":
		L.append("== مؤقّتات دقيقة لكل دالة (قياس حقيقي بالميكروثانية، منذ آخر تقرير) ==")
		L.append(sc)
	# --- scripts ---------------------------------------------------------------------------------------------------------
	var cpu_ms: float = proc_ms + phys_ms
	var sw: Dictionary = {}
	for p in _scr:
		sw[p] = (_scr[p] as ScriptTally).w
	L.append("== أثقل السكربتات: العدّ دقيق، الـ ms تقدير (توزيع process+physics = %s ms بالأوزان) ==" % _ms(cpu_ms))
	var i: int = 0
	for e in _top(sw, TOP_SCRIPTS):
		var st: ScriptTally = _scr[e[1]] as ScriptTally
		i += 1
		var share: float = float(e[0]) / maxf(a.cpu_w, 0.001)
		var d: String = _doc(st.scr)
		L.append("%d) %s | نسخ=%d process=%d physics=%d | ~%s ms (%d%%) | النوع: %s%s" % [
			i, e[1], st.n, st.proc, st.phys, _ms(cpu_ms * share), int(share * 100.0), st.cls, (" | ما هو: " + d) if d != "" else " | ما هو: (لا يوجد وصف في الملف)"])
	# --- subsystems ------------------------------------------------------------------------------------------------------
	var subw: Dictionary = {}
	for k in _sub:
		var t: Tally = _sub[k] as Tally
		subw[k] = t.cpu_w / maxf(a.cpu_w, 0.001) * cpu_ms + t.ren_w / maxf(a.ren_w, 0.001) * (ren_cpu + ren_gpu)
	L.append("== أثقل الأنظمة (العقدة الرئيسية / جزء الخريطة): عدّ دقيق + ~تقدير سكربت + ~تقدير رسم ==")
	i = 0
	for e in _top(subw, TOP_SUBS):
		var t: Tally = _sub[e[1]] as Tally
		i += 1
		var main_script: String = ""
		var best: int = 0
		for p in t.top_script:
			if int(t.top_script[p]) > best:
				best = int(t.top_script[p])
				main_script = String(p).get_file()
		L.append("%d) %s | عقد=%d | process=%d physics=%d | مجسمات=%d أسطح=%d | أضواء=%d بظل=%d | جسيمات=%d/%d | هياكل=%d | أنيميشن=%d+%d | أجسام=%d | أشعة=%d | أصوات=%d | ~سكربت %s ms + ~رسم %s ms | أهم سكربت: %s" % [
			i, e[1], t.n, t.proc, t.phys, t.mesh, t.surf, t.lights, t.shadow_lights, t.parts, t.part_amt, t.skel, t.anim_tree, t.anim_player,
			t.bodies, t.rays, t.audio, _ms(t.cpu_w / maxf(a.cpu_w, 0.001) * cpu_ms), _ms(t.ren_w / maxf(a.ren_w, 0.001) * (ren_cpu + ren_gpu)),
			main_script if main_script != "" else "(بدون)"])
	# --- classes --------------------------------------------------------------------------------------------------------
	var cl: Array = []
	for e in _top(_cls, TOP_CLASSES):
		cl.append("%s=%d" % [e[1], int(e[0])])
	L.append("== أكثر أنواع العقد عدداً ==  " + " | ".join(cl))
	# --- textures / audio -------------------------------------------------------------------------------------------------------
	var tw: Dictionary = {}
	var tex_total: int = 0
	for k in _tex:
		var b: int = int((_tex[k] as Array)[3])
		tw[k] = b
		tex_total += b
	L.append("== أثقل الخامات الظاهرة (تقدير الحجم في VRAM) | مجموع الخامات المرئية ~%s MB من %d خامة ==" % [_mb(tex_total), _tex.size()])
	for e in _top(tw, TOP_TEX):
		var tt: Array = _tex[e[1]] as Array
		L.append("   %s | %dx%d | ~%s MB" % [tt[0], tt[1], tt[2], _mb(int(tt[3]))])
	if not _audio.is_empty():
		var au: Array = []
		for e in _top(_audio, TOP_AUDIO):
			au.append("%s x%d" % [String(e[1]).get_file(), int(e[0])])
		L.append("== أصوات تعمل الآن ==  " + " | ".join(au))
	# --- rule-based suspects --------------------------------------------------------------------------------------------------
	var sus: Array = []
	if a.shadow_lights > 8:
		sus.append("أضواء بظل كثيرة (%d): كل ضوء بظل يعيد رسم المشهد" % a.shadow_lights)
	if a.cpu_parts > 1500:
		sus.append("جسيمات CPU كثيرة (%d جسيمة): تُحسب على المعالج كل إطار" % a.cpu_parts)
	if a.skel > 25:
		sus.append("هياكل عظمية ظاهرة كثيرة (%d، عظام=%d): تحريك + تشويه" % [a.skel, a.bones])
	if a.anim_tree > 30:
		sus.append("AnimationTree فعّال كثير (%d)" % a.anim_tree)
	if a.proc + a.phys > 1500:
		sus.append("عقد سكربت تعمل كل إطار كثيرة (%d): فكّر بتخفيف أو إيقاف ما لا يُرى" % (a.proc + a.phys))
	if a.viewports > 2:
		sus.append("SubViewport يرسم كل إطار (%d)" % a.viewports)
	if a.rigid_awake > 60:
		sus.append("RigidBody مستيقظ كثير (%d)" % a.rigid_awake)
	if a.rays > 150:
		sus.append("RayCast/ShapeCast فعّال كثير (%d)" % a.rays)
	if int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) > 100:
		sus.append("عقد يتيمة (لم تُحذف ولم تُضف للمشهد): تسريب")
	if tex_total > 600 * 1048576:
		sus.append("خامات مرئية ضخمة (~%s MB)" % _mb(tex_total))
	if int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)) > 2500:
		sus.append("draw calls عالية (%d)" % int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	L.append("== مشتبهات (قواعد على الأرقام أعلاه) ==  " + (" | ".join(sus) if not sus.is_empty() else "لا شيء تجاوز الحدود"))
	return "\n".join(L)
