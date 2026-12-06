class_name CleanFps
extends Node
## Clean FPS meter. It uses NOTHING from RenderingServer (no render-time measuring, no render info, no surface reads): only the wall-clock time between
## two frames, so it does not change what it measures. While the setting "clean_fps" is on, GameMonitor / FrameGovernor / PerfRecord switch their
## own measuring off (see their checks). Shows a small label (updated twice a second) and writes one "[CLEAN FPS]" line every 10 s to the log.
## Use it on a Release export: avg FPS, 1% low (99th percentile frame time) and the worst frame, over the last 10 seconds.

const WINDOW_S := 10
const UPDATE_S := 0.5

static var _inst: CleanFps = null

var _last_us: int = 0
var _sec_t: float = 0.0
var _upd_t: float = 0.0
var _cur := PackedFloat32Array()         # frame times (ms) of the current second
var _ring: Array = []                     # last WINDOW_S seconds of PackedFloat32Array
var _since_log: int = 0
var _layer: CanvasLayer = null
var _label: Label = null
var _on: bool = false


static func install(host: Node) -> void:
	if _inst != null and is_instance_valid(_inst):
		return
	_inst = CleanFps.new()
	_inst.name = "CleanFps"
	_inst.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(_inst)


func _set_on(on: bool) -> void:
	if on == _on:
		return
	_on = on
	_cur = PackedFloat32Array()
	_ring.clear()
	_sec_t = 0.0
	_upd_t = 0.0
	_since_log = 0
	_last_us = Time.get_ticks_usec()
	if _layer != null:
		_layer.visible = on
	if on and _layer == null:
		_layer = CanvasLayer.new()
		_layer.layer = 128
		add_child(_layer)
		_label = Label.new()
		_label.position = Vector2(12, 8)
		_label.add_theme_font_size_override("font_size", 18)
		_label.add_theme_color_override("font_color", Color(0.4, 1.0, 0.5))
		_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
		_label.add_theme_constant_override("outline_size", 6)
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_layer.add_child(_label)
	if on:
		push_warning("[CLEAN FPS] started: all render-time measuring and census are off | scale3d=%.2f fps_limit=%d vsync=%s tex=%dMB vram=%dMB" % [
			get_viewport().scaling_3d_scale, Engine.max_fps, str(DisplayServer.window_get_vsync_mode()),
			int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0), int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0)])


func _process(delta: float) -> void:
	var want: bool = bool(preload("res://ui/GameSettings.gd").get_value("clean_fps"))
	if want != _on:
		_set_on(want)
	if not _on:
		return
	var now: int = Time.get_ticks_usec()
	var ms: float = float(now - _last_us) / 1000.0
	_last_us = now
	_cur.append(ms)
	_sec_t += delta
	_upd_t += delta
	if _sec_t >= 1.0:
		_sec_t = 0.0
		_ring.append(_cur)
		_cur = PackedFloat32Array()
		if _ring.size() > WINDOW_S:
			_ring.pop_front()
		_since_log += 1
	if _upd_t >= UPDATE_S and not _ring.is_empty():
		_upd_t = 0.0
		var st: Dictionary = _stats()
		_label.text = "%d FPS  (%.1f ms)\n1%% low %d FPS  |  worst %d ms" % [int(st["fps"]), st["avg"], int(st["low"]), int(st["worst"])]
		if _since_log >= WINDOW_S:
			_since_log = 0
			var sc: Node = get_tree().current_scene
			push_warning("[CLEAN FPS] avg %.1f fps (%.1f ms) | 1%% low %.1f fps | worst %.0f ms | frames %d / %d s | scene=%s" % [
				st["fps"], st["avg"], st["low"], st["worst"], int(st["n"]), WINDOW_S, str(sc.name) if sc != null else ""])


func _stats() -> Dictionary:
	var all := PackedFloat32Array()
	for a in _ring:
		all.append_array(a as PackedFloat32Array)
	var n: int = all.size()
	if n == 0:
		return {"fps": 0.0, "avg": 0.0, "low": 0.0, "worst": 0.0, "n": 0}
	var sum: float = 0.0
	for v in all:
		sum += v
	all.sort()
	var p99: float = all[mini(n - 1, int(float(n) * 0.99))]
	var avg: float = sum / float(n)
	return {"fps": 1000.0 / maxf(avg, 0.001), "avg": avg, "low": 1000.0 / maxf(p99, 0.001), "worst": all[n - 1], "n": n}
