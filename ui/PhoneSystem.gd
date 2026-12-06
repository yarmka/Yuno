extends CanvasLayer
class_name PhoneSystem
## The in-game phone (Android 15 look). Opened by the phone button of the HUD (bottom-right corner) or by the P key.
##  - Home screen: wallpaper, clock + date, app grid, dock, search pill, gesture bar. No status bar, no notification shade.
##  - Tap an app: it grows out of its icon. Back = Android back key / Esc / the arrow in the app / swipe up (or tap)
##    on the gesture bar at the bottom. Back on the home screen closes the phone.
##  - Tap outside the phone to close it. The game keeps running while the phone is open; only the player's controls are locked.
##  - The settings app opens the full-screen settings (ui/SettingsScreen.gd).
## Contents of the apps live in ui/PhoneApps.gd, icons + wallpaper in ui/PhoneIcons.gd.

const FpsMode = preload("res://world/maps/FpsMode.gd")
const MineState = preload("res://world/maps/MineState.gd")

signal opened
signal closed
signal app_opened(app_id: String)
signal app_closed(app_id: String)

const GS = preload("res://ui/GameSettings.gd")
const UI = preload("res://ui/UIKit.gd")
const Icons = preload("res://ui/Icons.gd")
const PhoneIcons = preload("res://ui/PhoneIcons.gd")
const PhoneApps = preload("res://ui/PhoneApps.gd")
const PS = preload("res://ui/PhoneSettings.gd")
const UiSfx = preload("res://ui/UiSfx.gd")

## Apps in the grid (row by row) and in the dock.
const GRID_APPS: Array[String] = ["maps", "ride", "military", "weather", "gallery", "music", "calendar", "clock", "files", "store", "sell", "settings"]
const DOCK_APPS: Array[String] = ["call", "messages", "browser", "camera"]

const WEEKDAYS: Array[String] = ["الأحد", "الاثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"]
const MONTHS: Array[String] = ["يناير", "فبراير", "مارس", "أبريل", "مايو", "يونيو", "يوليو", "أغسطس", "سبتمبر", "أكتوبر", "نوفمبر", "ديسمبر"]

var _open: bool = false
var _view: Vector2 = Vector2(1152.0, 648.0)
var _s: float = 1.0
var _touch: Node
var _locked_player: Node
var _root: Control
var _phone: Control
var _screen: Control
var _home: Control
var _app: Control
var _app_id: String = ""
var _clock_label: Label
var _date_label: Label
var _clock_timer: float = 0.0
var _anim: Tween
var _g_start: Vector2 = Vector2.ZERO
var _opened_msec: int = 0
var _g_index: int = -2 # -2 = no gesture running, -1 = mouse, >= 0 touch finger
var _sc_index: int = -1 # finger that is on a scrollable page of the open app (-1 = none)
var _sc_start: Vector2 = Vector2.ZERO
var _sc_from: int = 0
var _sc_scroll: ScrollContainer
var _sc_button: BaseButton
var _sc_dragging: bool = false
var _sc_fling: float = 0.0
var _sc_fling_scroll: ScrollContainer
var _admin: Node # world/AdminState.gd (server-synced admin switches), found lazily
var _toast_label: Label
var _wall_rect: TextureRect
var _names_shown: bool = true
var _wall_dim: ColorRect
var _toast_tween: Tween


func _ready() -> void:
	layer = 22
	add_to_group("phone_system")
	_root = Control.new()
	_root.name = "PhoneRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.gui_input.connect(_on_backdrop_input)
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.5)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)
	_root.visible = false
	_prewarm()


## Draw the icons one per frame at start-up so opening the phone for the first time does not stutter.
func _prewarm() -> void:
	for id in PhoneIcons.all_ids():
		PhoneIcons.icon(id)
		await get_tree().process_frame
	PhoneIcons.wallpaper()


var _find_at := 0   # throttle: group lookups every 0.5s instead of every frame

func _process(delta: float) -> void:
	_scroll_fling(delta)
	if (_touch == null or not is_instance_valid(_touch)) and Time.get_ticks_msec() >= _find_at:
		_find_at = Time.get_ticks_msec() + 500
		var found: Array[Node] = get_tree().get_nodes_in_group("touch_controls")
		if not found.is_empty():
			_touch = found[0]
			if not _touch.button_pressed.is_connected(_on_hud_button):
				_touch.button_pressed.connect(_on_hud_button)
	if _admin == null or not is_instance_valid(_admin):
		_bind_admin()
	if _open:
		_clock_timer -= delta
		if _clock_timer <= 0.0:
			_clock_timer = 0.5
			_update_clock()
		if _player_dead() or MineState.is_inside():   # walked into a cave with the phone open: it closes
			close()


# ------------------------------------------------------------------ public API
func is_open() -> bool:
	return _open


## Scales a design size (the phone screen is designed as 360 x 780) to pixels.
func d(x: float) -> int:
	return int(round(x * _s))


func toggle() -> void:
	if _open:
		close()
	else:
		open()


func open() -> void:
	if FpsMode.active or MineState.is_inside():   # the FPS team map and the mining caves: no phone, no apps
		return
	if _open or _player_dead() or _other_ui_open():
		return
	_open = true
	_opened_msec = Time.get_ticks_msec()
	_view = get_viewport().get_visible_rect().size
	_build_phone()
	_root.visible = true
	if _touch != null and is_instance_valid(_touch):
		_touch.call("set_input_blocked", true)
	var players: Array[Node] = get_tree().get_nodes_in_group("player")
	if not players.is_empty():
		_locked_player = players[0]
		_locked_player.set("controls_locked", true)
	_kill_anim()
	_phone.modulate.a = 0.0
	_phone.position.y += float(d(70))
	_anim = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_anim.tween_property(_phone, "modulate:a", 1.0, 0.2)
	_anim.tween_property(_phone, "position:y", _phone.position.y - float(d(70)), 0.26)
	opened.emit()


func close() -> void:
	if not _open:
		return
	_open = false
	_g_index = -2
	_kill_anim()
	_root.visible = false
	if _phone != null:
		_phone.queue_free()
		_phone = null
	_screen = null
	_home = null
	_app = null
	_app_id = ""
	if _locked_player != null and is_instance_valid(_locked_player):
		_locked_player.set("controls_locked", false)
	_locked_player = null
	if _touch != null and is_instance_valid(_touch) and not _other_ui_open():
		_touch.call("set_input_blocked", false)
	closed.emit()


func open_app(app_id: String, origin: Vector2 = Vector2(-1, -1)) -> void:
	if not _open or _app != null or not PhoneIcons.DEFS.has(app_id):
		return
	if app_id == "maps" and is_map_disabled():
		_toast("الخريطة معطّلة من قبل المسؤول")
		return
	feedback()
	_app_id = app_id
	_app = Control.new()
	_app.name = "App_" + app_id
	_app.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := Panel.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.add_theme_stylebox_override("panel", UI.box(PhoneApps.background(app_id), 0, Color(0, 0, 0, 0), 0, 0, 0))
	_app.add_child(bg)
	var content := Control.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_bottom = -float(d(26)) # keep the gesture bar free
	_app.add_child(content)
	_screen.add_child(_app)
	_screen.move_child(_app, _home.get_index() + 1)
	PhoneApps.build(app_id, self, content)
	if origin.x < 0.0:
		origin = _screen.global_position + _screen.size * 0.5
	_app.pivot_offset = origin - _screen.global_position
	_app.scale = Vector2(0.16, 0.16)
	_app.modulate.a = 0.0
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_app, "scale", Vector2.ONE, 0.3)
	tw.tween_property(_app, "modulate:a", 1.0, 0.18)
	tw.tween_property(_home, "modulate:a", 0.0, 0.25)
	app_opened.emit(app_id)


## Tap sound + vibration, each controlled by the phone settings (Sound & touch).
func feedback() -> void:
	if bool(PS.get_value("touch_sound")):
		UiSfx.play(get_tree())
	if bool(PS.get_value("haptics")) and OS.has_feature("mobile"):
		Input.vibrate_handheld(15, 0.3)


func close_app() -> void:
	if _app == null:
		return
	var old: Control = _app
	var id: String = _app_id
	_app = null
	_app_id = ""
	old.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(old, "scale", Vector2(0.16, 0.16), 0.22)
	tw.tween_property(old, "modulate:a", 0.0, 0.2)
	if _home != null:
		tw.tween_property(_home, "modulate:a", 1.0, 0.2)
	tw.chain().tween_callback(old.queue_free)
	app_closed.emit(id)


## Back: leaves the open app, or closes the phone from the home screen.
func go_back() -> void:
	if _app != null:
		close_app()
	else:
		close()


# ------------------------------------------------------------------ admin switches (world/AdminState.gd)
## True while an admin has switched the map off for everybody. The map app is then hidden and cannot be opened.
func is_map_disabled() -> bool:
	return _admin != null and is_instance_valid(_admin) and bool(_admin.get("map_disabled"))


## The home grid without the apps an admin has switched off (the others move up to fill the gap).
func _grid_apps() -> Array[String]:
	var out: Array[String] = []
	for id in GRID_APPS:
		if id == "maps" and is_map_disabled():
			continue
		out.append(id)
	return out


func _bind_admin() -> void:
	var found: Node = get_tree().get_first_node_in_group("admin_state")
	if found == null:
		return
	_admin = found
	if found.has_signal("map_disabled_changed") and not found.is_connected("map_disabled_changed", _on_map_disabled_changed):
		found.connect("map_disabled_changed", _on_map_disabled_changed)
	if is_map_disabled():
		_on_map_disabled_changed(true)


## The admin switched the map on or off (also arrives from the server for a player who just joined).
func _on_map_disabled_changed(disabled: bool) -> void:
	if not _open:
		return # the home grid is built from the current state every time the phone opens
	var kicked: bool = disabled and _app_id == "maps"
	if kicked:
		close_app()
	_rebuild_home()
	if kicked:
		_toast("تم تعطيل الخريطة من قبل المسؤول")


func _rebuild_home() -> void:
	if _home == null or not is_instance_valid(_home):
		return
	for child in _home.get_children():
		_home.remove_child(child)
		child.queue_free()
	_build_home()
	_update_clock()


## Small message pill near the bottom of the phone screen; fades out by itself.
func _toast(text: String) -> void:
	if _screen == null or not is_instance_valid(_screen):
		return
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	if _toast_label == null or not is_instance_valid(_toast_label) or _toast_label.get_parent() != _screen:
		_toast_label = UI.label(text, d(14), Color.WHITE, true)
		_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_toast_label.z_index = 6
		_toast_label.add_theme_stylebox_override("normal", UI.box(Color(0.12, 0.13, 0.17, 0.96), d(18), Color(1, 1, 1, 0.12), maxi(1, d(1)), d(12), d(8)))
		_toast_label.anchor_left = 0.0
		_toast_label.anchor_right = 1.0
		_toast_label.anchor_top = 1.0
		_toast_label.anchor_bottom = 1.0
		_toast_label.offset_left = float(d(22))
		_toast_label.offset_right = -float(d(22))
		_toast_label.offset_top = -float(d(92))
		_toast_label.offset_bottom = -float(d(40))
		_screen.add_child(_toast_label)
	_toast_label.text = text
	_toast_label.modulate.a = 0.0
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast_label, "modulate:a", 1.0, 0.18)
	_toast_tween.tween_interval(2.2)
	_toast_tween.tween_property(_toast_label, "modulate:a", 0.0, 0.4)


# ------------------------------------------------------------------ input
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_P:
		if _open:
			close()
		else:
			open()
		if _open or not _other_ui_open():
			get_viewport().set_input_as_handled()
		return
	if _open and event.is_action_pressed("ui_cancel"):
		GS.back_frame = Engine.get_process_frames()
		go_back()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and _open:
		GS.back_frame = Engine.get_process_frames()
		go_back()


func _on_hud_button(id: String) -> void:
	if id == "phone":
		toggle()


## Taps on the dark area around the phone close it.
func _on_backdrop_input(event: InputEvent) -> void:
	# The same touch that pressed the HUD phone button also reaches this backdrop right after open(): ignore it,
	# otherwise the phone closes in the very frame it opened.
	if Time.get_ticks_msec() - _opened_msec < 450:
		return
	var pressed: bool = false
	if event is InputEventMouseButton:
		pressed = (event as InputEventMouseButton).pressed
	elif event is InputEventScreenTouch:
		pressed = (event as InputEventScreenTouch).pressed
	if pressed:
		close()


## Gesture bar at the bottom of the phone: swipe up or tap = home. Watches every touch / click without consuming it.
func _input(event: InputEvent) -> void:
	if not _open or _screen == null:
		return
	_scroll_input(event)
	var pos: Vector2 = Vector2.ZERO
	var index: int = -1
	var is_down: bool = false
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		pos = (event as InputEventMouseButton).position
		is_down = (event as InputEventMouseButton).pressed
	elif event is InputEventScreenTouch:
		pos = (event as InputEventScreenTouch).position
		index = (event as InputEventScreenTouch).index
		is_down = (event as InputEventScreenTouch).pressed
	else:
		return
	if is_down:
		var rect: Rect2 = _screen.get_global_rect()
		var zone := Rect2(rect.position.x, rect.end.y - float(d(34)), rect.size.x, float(d(34)))
		if _g_index == -2 and zone.has_point(pos):
			_g_index = index
			_g_start = pos
	elif index == _g_index:
		_g_index = -2
		var moved: Vector2 = pos - _g_start
		var swipe_up: bool = moved.y < -float(d(36))
		var tap: bool = moved.length() < float(d(12))
		if (swipe_up or tap) and _app != null:
			close_app()


## Finger-drag scrolling for pages of the open app. The first ScrollContainer under the finger moves with it; a press that
## turns into a drag does not count as a button press (the button under the finger is disabled until the finger lifts).
func _scroll_input(event: InputEvent) -> void:
	if _app == null:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			if _sc_index != -1:
				return
			var hit: Dictionary = {"scroll": null, "button": null}
			_find_scroll(_app, st.position, hit)
			if hit["scroll"] == null:
				return
			_sc_fling = 0.0
			_sc_index = st.index
			_sc_start = st.position
			_sc_scroll = hit["scroll"]
			_sc_button = hit["button"]
			_sc_from = _sc_scroll.scroll_vertical
			_sc_dragging = false
		elif st.index == _sc_index:
			var was_dragging: bool = _sc_dragging
			var btn: BaseButton = _sc_button
			_sc_index = -1
			_sc_button = null
			_sc_dragging = false
			if btn != null and is_instance_valid(btn):
				btn.set_deferred("disabled", false)
			if was_dragging:
				_sc_fling_scroll = _sc_scroll
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index != _sc_index or _sc_scroll == null or not is_instance_valid(_sc_scroll):
			return
		var delta: Vector2 = sd.position - _sc_start
		if not _sc_dragging:
			if absf(delta.y) < float(d(10)):
				return
			_sc_dragging = true
			if _sc_button != null and is_instance_valid(_sc_button):
				_sc_button.disabled = true # cancels the press: no button fires after a scroll
		_sc_scroll.scroll_vertical = _sc_from - int(delta.y)
		_sc_fling = lerpf(_sc_fling, -sd.relative.y / maxf(get_process_delta_time(), 0.001), 0.4)


func _find_scroll(node: Node, pos: Vector2, hit: Dictionary) -> void:
	if node is CanvasItem and not (node as CanvasItem).visible:
		return
	if node is ScrollContainer:
		if not (node as ScrollContainer).get_global_rect().has_point(pos):
			return
		hit["scroll"] = node
	elif node is BaseButton:
		var b := node as BaseButton
		if not b.disabled and b.get_global_rect().has_point(pos):
			hit["button"] = b
	for child in node.get_children():
		_find_scroll(child, pos, hit)


func _scroll_fling(delta: float) -> void:
	# momentum after a swipe
	if _sc_fling_scroll != null:
		if not is_instance_valid(_sc_fling_scroll) or _sc_index != -1 or absf(_sc_fling) < 30.0:
			_sc_fling_scroll = null
			_sc_fling = 0.0
			return
		_sc_fling_scroll.scroll_vertical += int(_sc_fling * delta)
		_sc_fling = move_toward(_sc_fling, 0.0, absf(_sc_fling) * 3.5 * delta + 20.0 * delta)


func _other_ui_open() -> bool:
	for group in ["pause_menu", "settings_screen", "chat_system"]:
		var n: Node = get_tree().get_first_node_in_group(group)
		if n != null and n.has_method("is_open") and bool(n.call("is_open")):
			return true
	return false


func _player_dead() -> bool:
	var players: Array[Node] = get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return false
	var health: Variant = players[0].get("health")
	return health != null and bool(health.is_dead)


func _kill_anim() -> void:
	if _anim != null and _anim.is_valid():
		_anim.kill()
	_anim = null


# ------------------------------------------------------------------ building the phone
func _build_phone() -> void:
	if _phone != null:
		_phone.queue_free()
	var ph: float = clampf(_view.y * 0.94, 300.0, 860.0)
	var pw: float = minf(ph * 0.47, _view.x * 0.9)
	_s = ph / 800.0
	var bezel: int = maxi(3, d(7))
	_phone = Panel.new()
	_phone.name = "Phone"
	_phone.layout_direction = Control.LAYOUT_DIRECTION_LTR # positions are placed by hand; Arabic order is done below
	_root.add_child(_phone)   # in the tree BEFORE position / size are set: on an Arabic (RTL) device the offsets of a control that is not in the tree yet get mirrored (the screen and the gesture bar ended up beside the phone)
	_phone.size = Vector2(pw, ph)
	# not centred: sits toward the right side of the screen (centre of the phone at ~64% of the width)
	var phone_x: float = clampf(_view.x * 0.64 - pw * 0.5, 0.0, maxf(_view.x - pw, 0.0))
	_phone.position = Vector2(phone_x, (_view.y - ph) * 0.5).round()
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(0.015, 0.015, 0.02)
	frame.set_corner_radius_all(d(46))
	frame.border_color = Color(0.22, 0.23, 0.28)
	frame.set_border_width_all(maxi(1, d(2)))
	frame.shadow_color = Color(0, 0, 0, 0.55)
	frame.shadow_size = d(26)
	frame.shadow_offset = Vector2(0, d(8))
	frame.anti_aliasing = true
	_phone.add_theme_stylebox_override("panel", frame)

	_screen = Panel.new()
	_screen.name = "Screen"
	_screen.layout_direction = Control.LAYOUT_DIRECTION_LTR
	_phone.add_child(_screen)
	_screen.position = Vector2(bezel, bezel)
	_screen.size = _phone.size - Vector2(bezel, bezel) * 2.0
	_screen.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	var glass := StyleBoxFlat.new()
	glass.bg_color = Color(0.06, 0.07, 0.12)
	glass.set_corner_radius_all(d(39))
	glass.anti_aliasing = true
	_screen.add_theme_stylebox_override("panel", glass)

	var wall := TextureRect.new()
	wall.texture = PS.wallpaper(PhoneIcons.wallpaper())
	_wall_rect = wall
	wall.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wall.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	wall.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	wall.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wall.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(wall)
	_wall_dim = ColorRect.new()
	_wall_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_wall_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(_wall_dim)
	apply_phone_settings()

	_home = Control.new()
	_home.name = "Home"
	_home.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen.add_child(_home)
	_build_home()

	# front camera punch hole
	var hole := Panel.new()
	var hs: int = maxi(6, d(11))
	var hsb := StyleBoxFlat.new()
	hsb.bg_color = Color(0.0, 0.0, 0.0)
	hsb.set_corner_radius_all(hs)
	hsb.border_color = Color(0.12, 0.13, 0.17)
	hsb.set_border_width_all(maxi(1, d(1)))
	hole.add_theme_stylebox_override("panel", hsb)
	hole.layout_direction = Control.LAYOUT_DIRECTION_LTR
	_screen.add_child(hole)
	hole.size = Vector2(hs, hs)
	hole.position = Vector2((_screen.size.x - hs) * 0.5, d(14))
	hole.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# gesture bar
	var bar := Panel.new()
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(1, 1, 1, 0.82)
	bsb.set_corner_radius_all(d(3))
	bar.add_theme_stylebox_override("panel", bsb)
	bar.layout_direction = Control.LAYOUT_DIRECTION_LTR
	_screen.add_child(bar)
	bar.size = Vector2(d(112), maxi(3, d(4)))
	bar.position = Vector2((_screen.size.x - bar.size.x) * 0.5, _screen.size.y - d(12) - bar.size.y)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.z_index = 5
	_update_clock()
	_clock_timer = 1.0


func _build_home() -> void:
	var sw: float = _screen.size.x
	var margin: float = float(d(12))

	# clock + date
	var top := VBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_top = float(d(58))
	top.offset_bottom = float(d(190))
	top.add_theme_constant_override("separation", d(0))
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home.add_child(top)
	_clock_label = UI.label("--:--", d(66), Color.WHITE, true)
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(_clock_label)
	_date_label = UI.label("", d(18), Color(1, 1, 1, 0.82))
	_date_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_date_label.visible = bool(PS.get_value("show_date"))
	_names_shown = bool(PS.get_value("show_app_names"))
	top.add_child(_date_label)

	# app grid (4 columns)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	grid.offset_top = float(d(222))
	grid.offset_left = margin
	grid.offset_right = -margin
	grid.add_theme_constant_override("h_separation", 0)
	grid.add_theme_constant_override("v_separation", d(6))
	_home.add_child(grid)
	var cell_w: float = (sw - margin * 2.0) / 4.0
	for cell_id in _rtl_rows(_grid_apps(), 4):
		if cell_id.is_empty():
			grid.add_child(UI.spacer(float(d(96))))
		else:
			grid.add_child(_make_app_cell(cell_id, cell_w, bool(PS.get_value("show_app_names"))))

	# dock
	var dock := Panel.new()
	var dsb := UI.box(Color(1, 1, 1, 0.13), d(30), Color(1, 1, 1, 0.10), maxi(1, d(1)), 0, 0)
	dock.add_theme_stylebox_override("panel", dsb)
	dock.anchor_left = 0.0
	dock.anchor_right = 1.0
	dock.anchor_top = 1.0
	dock.anchor_bottom = 1.0
	dock.offset_left = margin
	dock.offset_right = -margin
	dock.offset_top = -float(d(176))
	dock.offset_bottom = -float(d(94))
	dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home.add_child(dock)
	var dock_row := HBoxContainer.new()
	dock_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dock_row.add_theme_constant_override("separation", 0)
	dock_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dock.add_child(dock_row)
	var dock_w: float = (sw - margin * 2.0) / float(DOCK_APPS.size())
	for dock_id in _rtl_rows(DOCK_APPS, 4):
		dock_row.add_child(_make_app_cell(dock_id, dock_w, false))

	# search pill (look only)
	var pill := Panel.new()
	pill.add_theme_stylebox_override("panel", UI.box(Color(1, 1, 1, 0.20), d(25), Color(1, 1, 1, 0.12), maxi(1, d(1)), 0, 0))
	pill.anchor_left = 0.0
	pill.anchor_right = 1.0
	pill.anchor_top = 1.0
	pill.anchor_bottom = 1.0
	pill.offset_left = margin + float(d(4))
	pill.offset_right = -margin - float(d(4))
	pill.offset_top = -float(d(84))
	pill.offset_bottom = -float(d(36))
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home.add_child(pill)
	var prow := HBoxContainer.new()
	prow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	prow.offset_left = float(d(18))
	prow.offset_right = -float(d(18))
	prow.add_theme_constant_override("separation", d(10))
	prow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(prow)
	# English layout: search icon on the left, microphone on the right
	var search_icon := Icons.make("search", Vector2(d(22), d(22)), Color(1, 1, 1, 0.9))
	search_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prow.add_child(search_icon)
	var hint := UI.label("ابحث", d(16), Color(1, 1, 1, 0.78))
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	prow.add_child(hint)
	var mic_icon := Icons.make("mic", Vector2(d(22), d(22)), Color(1, 1, 1, 0.9))
	mic_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prow.add_child(mic_icon)


## Arabic reading order for a left-to-right container: each row of `columns` apps is reversed (first app on the right)
## and a short last row is pushed to the right with empty ids on the left.
func _rtl_rows(ids: Array[String], columns: int) -> Array[String]:
	var out: Array[String] = []
	var i: int = 0
	while i < ids.size():
		var row: Array[String] = []
		for k in range(columns):
			row.append(ids[i + k] if i + k < ids.size() else "")
		out.append_array(row)   # English order: first app on the left (no reversing)
		i += columns
	return out


## One app: soft shadow, icon, optional name. The whole cell is a flat button.
func _make_app_cell(id: String, width: float, with_label: bool) -> Control:
	var isize: int = d(56)
	var cell := Control.new()
	cell.custom_minimum_size = Vector2(width, float(d(96)) if with_label else float(d(82)))
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var holder := Control.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.resized.connect(func() -> void: holder.pivot_offset = holder.size * 0.5)
	cell.add_child(holder)
	var top: float = float(d(6)) if with_label else float(d(13))

	var shadow := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.shadow_color = Color(0, 0, 0, 0.38)
	sb.shadow_size = d(7)
	sb.shadow_offset = Vector2(0, d(3))
	sb.set_corner_radius_all(int(isize * 0.34))
	shadow.add_theme_stylebox_override("panel", sb)
	shadow.anchor_left = 0.5
	shadow.anchor_right = 0.5
	shadow.offset_left = -float(isize) * 0.5
	shadow.offset_right = float(isize) * 0.5
	shadow.offset_top = top
	shadow.offset_bottom = top + float(isize)
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(shadow)

	var pic := TextureRect.new()
	pic.texture = PhoneIcons.icon(id)
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shadow.add_child(pic)

	if with_label:
		var label := UI.label(PhoneIcons.title(id), d(12), Color.WHITE)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.45))
		label.add_theme_constant_override("outline_size", maxi(1, d(3)))
		label.anchor_right = 1.0
		label.offset_left = float(d(2))
		label.offset_right = -float(d(2))
		label.offset_top = top + float(isize) + float(d(5))
		label.offset_bottom = top + float(isize) + float(d(24))
		holder.add_child(label)

	var btn := Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		btn.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	btn.button_down.connect(_press_cell.bind(holder, true))
	btn.button_up.connect(_press_cell.bind(holder, false))
	btn.pressed.connect(func() -> void:
		var origin: Vector2 = cell.get_global_rect().position + Vector2(cell.size.x * 0.5, top + float(isize) * 0.5)
		open_app(id, origin))
	cell.add_child(btn)
	return cell


func _press_cell(holder: Control, down: bool) -> void:
	if holder == null or not is_instance_valid(holder):
		return
	var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(holder, "scale", Vector2(0.9, 0.9) if down else Vector2.ONE, 0.1)


## Called by ui/PhoneSettings.gd after every change: wallpaper, dim, brightness, date, app names, clock format.
func apply_phone_settings() -> void:
	if _screen == null or not is_instance_valid(_screen):
		return
	if _wall_rect != null and is_instance_valid(_wall_rect):
		_wall_rect.texture = PS.wallpaper(PhoneIcons.wallpaper())
	if _wall_dim != null and is_instance_valid(_wall_dim):
		_wall_dim.color = Color(0, 0, 0, float(PS.get_value("wall_dim")))
	var b: float = float(PS.get_value("brightness"))
	_screen.self_modulate = Color(1, 1, 1, 1)
	_screen.modulate = Color(b, b, b, 1.0)
	if _date_label != null and is_instance_valid(_date_label):
		_date_label.visible = bool(PS.get_value("show_date"))
	var names_now: bool = bool(PS.get_value("show_app_names"))
	if names_now != _names_shown and _home != null and is_instance_valid(_home):
		_rebuild_home()
	_update_clock()


func _update_clock() -> void:
	if _clock_label == null or not is_instance_valid(_clock_label):
		return
	# In-game time (12-hour clock) from world/DayNightCycle.gd; falls back to the device clock if the cycle is missing.
	var dn: Node = get_tree().get_first_node_in_group("day_night")
	if dn != null and dn.has_method("clock_text") and not bool(PS.get_value("clock_24h")):
		_clock_label.text = String(dn.call("clock_text"))
	elif bool(PS.get_value("clock_24h")):
		var t24: Dictionary = Time.get_time_dict_from_system()
		_clock_label.text = "%02d:%02d" % [int(t24["hour"]), int(t24["minute"])]
	else:
		var t: Dictionary = Time.get_time_dict_from_system()
		var h24: int = int(t["hour"])
		var h12: int = h24 % 12
		if h12 == 0:
			h12 = 12
		_clock_label.text = "%d:%02d %s" % [h12, int(t["minute"]), "ص" if h24 < 12 else "م"]
	var dt: Dictionary = Time.get_date_dict_from_system()
	_date_label.text = "%s، %d %s" % [WEEKDAYS[int(dt["weekday"]) % 7], int(dt["day"]), MONTHS[clampi(int(dt["month"]) - 1, 0, 11)]]
