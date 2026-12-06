class_name PoliceFine
extends Node
## Police section 2: the fine and the death penalty. Created by WantedSystem (child node), so it needs no scene edit.
##
## The fine ("demand"): a cop that reached the player at 1-3 stars calls  PoliceFine.of(self).demand(cop).
##   * A big "دفع الغرامة" BUTTON appears with the demand. NOTHING is paid automatically: only when the player taps it he pays WantedSystem.fine()
##     (250 at 1 star, 600 at 2 stars, 1000 at 3 stars; if he has less, everything he has is taken), the stars go to 0 ("paid") and the cop leaves
##     (cops listen to `paid`).
##   * Running away after GRACE s (speed > RUN_SPEED), leaving the cop (> LEAVE_DIST m), shooting / hitting / ramming a cop, or not paying
##     within DEMAND_TIME s = he refused:  1 star -> 2 stars ("flee": more cops, they ram you, new demand later for 600)
##                                          2 stars -> 3 stars (the fine becomes 1000)
##                                          3 stars -> 4 stars (no fine any more: tyres are shot, then he is killed - section 6).
## Death: dying while wanted AND the police did it (cops call WantedSystem.note_police_hit() on every hit; at 4+ stars it always counts)
## takes ALL of the player's money (the normal 40 death penalty is included in that).
## Message on screen: top centre under the stars (Arabic labels + a progress bar); a toast after paying / losing the money.

signal demand_started(cop: Node)
signal paid(amount: int)
signal refused(stars_now: int)

const Wallet = preload("res://ui/Wallet.gd")
const UIKit = preload("res://ui/UIKit.gd")

const RUN_SPEED: float = 4.0        # m/s: faster than this after GRACE = running away
const GRACE: float = 1.5            # s after the demand starts before running counts as fleeing
const DEMAND_TIME: float = 25.0     # s to tap the pay button
const LEAVE_DIST: float = 45.0      # m from the cop = he got away
const REDEMAND_PAUSE: float = 6.0   # s after a refusal before the next demand can start
const ATTACK_CRIMES := ["resist", "hit_cop", "shoot_cop", "ram_cop", "kill_cop"]

var active: bool = false
var cop: Node3D = null

var _w: WantedSystem
var _t: float = 0.0
var _pause_t: float = 0.0
var _last_pos: Vector3 = Vector3.ZERO
var _has_last: bool = false
var _speed: float = 0.0
var _fine: int = 0
var _toast_t: float = 0.0
var _lbl_title: Label
var _lbl_sub: Label
var _lbl_toast: Label
var _bar: Control
var _root: Control
var _demand_box: Control
var _pay_btn: Button
var _any_btn: Button                # always available while wanted (the only way to lose the stars)


static func of(node: Node) -> PoliceFine:
	var w := WantedSystem.of(node)
	return w.get_node_or_null("PoliceFine") as PoliceFine if w != null else null


func _ready() -> void:
	name = "PoliceFine"
	_w = get_parent() as WantedSystem
	_w.crime_reported.connect(_on_crime)
	_w.player_died_wanted.connect(_on_died)
	_w.stars_changed.connect(func(_s: int, _o: int) -> void: _check_stars())
	_build_ui()


## A cop calls this when he is next to the player (1-3 stars). Safe to call every frame.
func demand(by: Node3D) -> void:
	if active or _pause_t > 0.0 or _w == null or _w.is_dead():
		return
	if _w.stars < 1 or _w.stars > 3:
		return
	active = true
	cop = by
	_t = 0.0
	_fine = _w.fine()
	push_warning("BREADCRUMB police: fine demand shown (stars=%d)" % _w.stars)
	_lbl_title.text = "قف!  غرامة %s %s" % [Wallet.fmt(_fine), Wallet.CURRENCY]
	_lbl_sub.text = "اضغط زر دفع الغرامة قبل ما ينتهي الوقت"
	_pay_btn.text = "دفع الغرامة   %s %s" % [Wallet.fmt(_fine), Wallet.CURRENCY]
	_bar.set_meta("left", 1.0)
	_demand_box.visible = true
	demand_started.emit(by)


func cancel() -> void:
	active = false
	cop = null
	_demand_box.visible = false


func _check_stars() -> void:
	if active and (_w.stars < 1 or _w.stars > 3):
		cancel()


func _player() -> Node3D:
	var p: Variant = _w.get("_player")
	return p as Node3D if p != null and is_instance_valid(p) else null


func _process(delta: float) -> void:
	if _pause_t > 0.0:
		_pause_t -= delta
	if _toast_t > 0.0:
		_toast_t -= delta
		_lbl_toast.modulate.a = clampf(_toast_t / 0.6, 0.0, 1.0)
		_lbl_toast.visible = _toast_t > 0.0
	var pl := _player()
	if pl != null and delta > 0.0:   # speed from the position (the same on foot and inside a car)
		if _has_last:
			_speed = lerpf(_speed, pl.global_position.distance_to(_last_pos) / delta, minf(1.0, delta * 8.0))
		_last_pos = pl.global_position
		_has_last = true
	_any_btn.visible = not active and pl != null and _w.stars > 0 and not _w.is_dead()
	if _any_btn.visible:
		_any_btn.text = "دفع الغرامة   %s %s" % [Wallet.fmt(_w.fine()), Wallet.CURRENCY]
	if not active:
		return
	if pl == null or _w.is_dead():
		cancel()
		return
	_t += delta
	if cop == null or not is_instance_valid(cop) or pl.global_position.distance_to(cop.global_position) > LEAVE_DIST:
		_refuse()
		return
	if _speed > RUN_SPEED and _t > GRACE:
		_refuse()   # he runs away instead of paying
		return
	_w.note_seen()   # the cop in front of him sees him
	if _t >= DEMAND_TIME:
		_refuse()
		return
	_bar.set_meta("left", 1.0 - _t / DEMAND_TIME)
	_bar.queue_redraw()


func _on_pay_any() -> void:
	if _w != null and _w.stars > 0 and not _w.is_dead():
		_fine = _w.fine()
		_pay()


## The player tapped the button.
func _on_pay_pressed() -> void:
	if active and _w != null and not _w.is_dead():
		_pay()


func _pay() -> void:
	var took: int = Wallet.lose(_fine, "fine")   # the HUD shows the red "-250"; with less money everything is taken
	cancel()
	_w.clear("paid")
	paid.emit(took)
	_show_toast("تم دفع الغرامة  -%s %s" % [Wallet.fmt(took), Wallet.CURRENCY], Color(0.45, 0.95, 0.5))


func _refuse() -> void:
	cancel()
	_pause_t = REDEMAND_PAUSE
	if _w.stars <= 1:
		_w.report("flee")             # 1 star -> 2 stars (new demand: 600)
	elif _w.stars == 2:
		_w.report("refuse_fine_600")  # 2 stars -> 3 stars (new demand: 1000)
	else:
		_w.refuse_fine()              # stays 3 stars (violent crimes add the rest)
	refused.emit(_w.stars)


func _on_crime(kind: String, _stars: int) -> void:
	if active and ATTACK_CRIMES.has(kind):
		_refuse()


func _on_died(stars: int, by_police: bool) -> void:
	cancel()
	if by_police or stars >= 4:
		var lost: int = Wallet.lose(Wallet.balance(), "death")
		if lost > 0:
			_show_toast("خسرت كل فلوسك  -%s %s" % [Wallet.fmt(lost), Wallet.CURRENCY], Color(1.0, 0.35, 0.3))


func _show_toast(text: String, col: Color) -> void:
	_lbl_toast.text = text
	_lbl_toast.add_theme_color_override("font_color", col)
	_toast_t = 3.5


func _label(size: int, col: Color) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", UIKit.font(true))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _place(c: Control, ax: float, left: float, top: float, right: float, bottom: float) -> void:
	c.anchor_left = ax
	c.anchor_right = ax if ax == 0.5 else 1.0
	c.anchor_top = 0.0
	c.anchor_bottom = 0.0
	c.offset_left = left
	c.offset_right = right
	c.offset_top = top
	c.offset_bottom = bottom


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 11
	add_child(layer)
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_root)
	_lbl_title = _label(30, Color(1.0, 0.42, 0.36))
	_place(_lbl_title, 0.0, 0, 76, 0, 120)
	_lbl_sub = _label(20, Color(1, 1, 1, 0.92))
	_place(_lbl_sub, 0.0, 0, 118, 0, 148)
	_bar = Control.new()
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(_bar, 0.5, -130, 154, 130, 162)
	_bar.draw.connect(_draw_bar)
	_pay_btn = Button.new()
	_pay_btn.focus_mode = Control.FOCUS_NONE
	_pay_btn.add_theme_font_override("font", UIKit.font(true))
	_pay_btn.add_theme_font_size_override("font_size", 26)
	_pay_btn.add_theme_color_override("font_color", Color.WHITE)
	_pay_btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	_pay_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	for st_name in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.12, 0.62, 0.30, 0.96) if st_name != "pressed" else Color(0.08, 0.45, 0.22, 1.0)
		sb.set_corner_radius_all(14)
		sb.set_border_width_all(2)
		sb.border_color = Color(1, 1, 1, 0.55)
		sb.content_margin_left = 18.0
		sb.content_margin_right = 18.0
		_pay_btn.add_theme_stylebox_override(st_name, sb)
	_place(_pay_btn, 0.5, -170, 176, 170, 236)
	_pay_btn.pressed.connect(_on_pay_pressed)
	_any_btn = Button.new()
	_any_btn.focus_mode = Control.FOCUS_NONE
	_any_btn.add_theme_font_override("font", UIKit.font(true))
	_any_btn.add_theme_font_size_override("font_size", 20)
	for st_name in ["normal", "hover", "pressed", "focus"]:
		_any_btn.add_theme_stylebox_override(st_name, _pay_btn.get_theme_stylebox(st_name))
	_place(_any_btn, 0.5, -120, 12, 120, 56)
	_any_btn.visible = false
	_any_btn.pressed.connect(_on_pay_any)
	_root.add_child(_any_btn)
	_lbl_toast = _label(28, Color.WHITE)
	_place(_lbl_toast, 0.0, 0, 76, 0, 120)
	_lbl_toast.visible = false
	_root.add_child(_lbl_toast)
	var demand_box := Control.new()   # everything of the demand is hidden / shown together
	demand_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	demand_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	demand_box.visible = false
	_root.add_child(demand_box)
	for c in [_lbl_title, _lbl_sub, _bar, _pay_btn]:
		demand_box.add_child(c)
	_demand_box = demand_box


func _draw_bar() -> void:
	var r := Rect2(Vector2.ZERO, _bar.size)
	_bar.draw_rect(r, Color(0, 0, 0, 0.55))
	var left: float = float(_bar.get_meta("left", 1.0))
	_bar.draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(left, 0.0, 1.0), r.size.y)), Color(1.0, 0.75, 0.2, 0.9))
