extends "res://world/perf/PerfApi.gd"


func _ready() -> void:
	add_to_group("perf_logger")
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -101


## يضيف حدث مكتوب للّوق (يتجاهل إذا التسجيل مطفي).
static func mark(tree: SceneTree, text: String) -> void:
	var n: Node = tree.get_first_node_in_group("perf_logger")
	if n != null:
		n.call("add_event", text)


func add_event(text: String) -> void:
	if not _recording:
		return
	_events.append([_now(), text])
	if _events.size() > MAX_EVENTS:
		_events.pop_front()


func is_recording() -> bool:
	return _recording


func sample_count() -> int:
	return _samples.size()


## كم ثانية مسجّلة حالياً (حتى 120).
func recorded_seconds() -> float:
	if _samples.is_empty():
		return 0.0
	return minf(WINDOW_SEC, float(_samples[_samples.size() - 1]["t"]) - float(_samples[0]["t"]) + TICK)


func _now() -> float:
	return float(Time.get_ticks_msec() - _t0_ms) / 1000.0


func _process(delta: float) -> void:
	var on: bool = bool(GS.get_value("perf_log")) and not bool(GS.get_value("clean_fps"))
	if on != _recording:
		_set_recording(on)
	if not _recording:
		return
	var ms: float = delta * 1000.0
	_acc_time += delta
	_acc_frames += 1
	_acc_sum += ms
	_acc_max = maxf(_acc_max, ms)
	_acc_min = minf(_acc_min, ms)
	if ms > HITCH_MS:
		_hitches.append(Vector2(_now(), ms))
		if _hitches.size() > MAX_HITCHES:
			_hitches.pop_front()
	if _acc_time >= TICK:
		_take_sample()


func _set_recording(on: bool) -> void:
	_recording = on
	var vp: RID = get_viewport().get_viewport_rid()
	if on:
		_samples.clear()
		_hitches.clear()
		_events.clear()
		_t0_ms = Time.get_ticks_msec()
		_reset_acc()
		RenderingServer.viewport_set_measure_render_time(vp, true)
		_events.append([0.0, "بدأ التسجيل"])
		_say("التسجيل شغّال (آخر دقيقتين تُحفظ)")
	else:
		RenderingServer.viewport_set_measure_render_time(vp, false)
		_events.append([_now(), "توقف التسجيل"])
		_say("التسجيل متوقف - يمكنك تحميل ما سُجّل")


func _reset_acc() -> void:
	_acc_time = 0.0
	_acc_frames = 0
	_acc_sum = 0.0
	_acc_max = 0.0
	_acc_min = 1.0e9


func _mon(m: Performance.Monitor) -> float:
	return float(Performance.get_monitor(m))


func _take_sample() -> void:
	var vp: RID = get_viewport().get_viewport_rid()
	var avg_ms: float = _acc_sum / float(maxi(_acc_frames, 1))
	var cam: Camera3D = get_viewport().get_camera_3d()
	var cp: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	var s: Dictionary = {
		"t": _now(),
		"fps": float(_acc_frames) / maxf(_acc_time, 0.001),
		"avg_ms": avg_ms,
		"max_ms": _acc_max,
		"min_ms": _acc_min,
		"gpu_ms": RenderingServer.viewport_get_measured_render_time_gpu(vp),
		"cpu_ms": RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu(),
		"script_ms": _mon(Performance.TIME_PROCESS) * 1000.0,
		"phys_ms": _mon(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		"draws": int(_mon(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"objects": int(_mon(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"tris_k": _mon(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0,
		"nodes": int(_mon(Performance.OBJECT_NODE_COUNT)),
		"orphans": int(_mon(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"objs": int(_mon(Performance.OBJECT_COUNT)),
		"ram_mb": _mon(Performance.MEMORY_STATIC) / 1048576.0,
		"vram_mb": _mon(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		"tex_mb": _mon(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0,
		"buf_mb": _mon(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0,
		"p3d_active": int(_mon(Performance.PHYSICS_3D_ACTIVE_OBJECTS)),
		"p3d_pairs": int(_mon(Performance.PHYSICS_3D_COLLISION_PAIRS)),
		"p3d_islands": int(_mon(Performance.PHYSICS_3D_ISLAND_COUNT)),
		"cam_x": cp.x, "cam_y": cp.y, "cam_z": cp.z,
		"paused": 1 if get_tree().paused else 0,
		"scale3d": get_viewport().scaling_3d_scale,
	}
	_samples.append(s)
	var oldest: float = _now() - WINDOW_SEC
	while _samples.size() > 1 and float(_samples[0]["t"]) < oldest:
		_samples.pop_front()
	while not _hitches.is_empty() and _hitches[0].x < oldest:
		_hitches.pop_front()
	while not _events.is_empty() and float(_events[0][0]) < oldest:
		_events.pop_front()
	_reset_acc()


func _col(v: Variant) -> String:
	if v is float:
		return "%.2f" % float(v)
	return str(v)
