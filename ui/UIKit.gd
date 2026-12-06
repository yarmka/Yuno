extends RefCounted
## Small shared toolkit for the code-built UIs (settings, chat, phone): fonts, flat styleboxes, labels, buttons.
## Use through:  const UI = preload("res://ui/UIKit.gd")

const TEXT := Color(0.95, 0.96, 0.98)
const MUTED := Color(0.62, 0.66, 0.72)
const ACCENT := Color(0.26, 0.60, 0.98)
const DANGER := Color(0.86, 0.22, 0.24)
const GOOD := Color(0.30, 0.80, 0.45)
const SURFACE := Color(0.10, 0.11, 0.14, 0.97)
const SURFACE_2 := Color(0.15, 0.17, 0.21, 1.0)
const SURFACE_3 := Color(0.20, 0.23, 0.28, 1.0)

static var _font: SystemFont
static var _font_bold: SystemFont


static func font(bold: bool = false) -> SystemFont:
	if _font == null:
		_font = SystemFont.new()
		_font.font_names = PackedStringArray(["Noto Sans Arabic UI", "Noto Sans Arabic", "Noto Naskh Arabic", "Roboto", "Arial", "sans-serif"])
		_font.font_weight = 450
		_font_bold = SystemFont.new()
		_font_bold.font_names = _font.font_names
		_font_bold.font_weight = 700
	return _font_bold if bold else _font


static func box(color: Color, radius: int = 14, border: Color = Color(0, 0, 0, 0), border_w: int = 0, mh: int = 16, mv: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.content_margin_left = mh
	sb.content_margin_right = mh
	sb.content_margin_top = mv
	sb.content_margin_bottom = mv
	sb.anti_aliasing = true
	return sb


static func label(text: String, size: int = 22, color: Color = TEXT, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(bold))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func button(text: String, color: Color = SURFACE_3, size: int = 22, min_h: int = 56, radius: int = 14) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, min_h)
	b.add_theme_font_override("font", font(true))
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", TEXT)
	style_button(b, color, radius)
	return b


static func style_button(b: Button, color: Color, radius: int = 14) -> void:
	b.add_theme_stylebox_override("normal", box(color, radius))
	b.add_theme_stylebox_override("hover", box(color.lightened(0.10), radius))
	b.add_theme_stylebox_override("pressed", box(color.darkened(0.15), radius))
	b.add_theme_stylebox_override("focus", box(color, radius))
	b.add_theme_stylebox_override("disabled", box(color, radius))


static func slider_style(s: HSlider, accent: Color = ACCENT) -> void:
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.14)
	track.set_corner_radius_all(6)
	track.content_margin_top = 5
	track.content_margin_bottom = 5
	var fill := StyleBoxFlat.new()
	fill.bg_color = accent
	fill.set_corner_radius_all(6)
	fill.content_margin_top = 5
	fill.content_margin_bottom = 5
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	# round thumb drawn from a generated texture
	var tex := _thumb_texture()
	s.add_theme_icon_override("grabber", tex)
	s.add_theme_icon_override("grabber_highlight", tex)
	s.add_theme_icon_override("grabber_disabled", tex)


static var _thumb: Texture2D


static func _thumb_texture() -> Texture2D:
	if _thumb != null:
		return _thumb
	var size := 40
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := Vector2(size, size) * 0.5
	for y in range(size):
		for x in range(size):
			var d: float = Vector2(x + 0.5, y + 0.5).distance_to(c)
			var a: float = clampf(c.x - 1.5 - d, 0.0, 1.0)
			var shadow: float = clampf(c.x - d, 0.0, 1.0) * 0.35
			if a > 0.0:
				img.set_pixel(x, y, Color(1, 1, 1, a))
			elif shadow > 0.0:
				img.set_pixel(x, y, Color(0, 0, 0, shadow))
	_thumb = ImageTexture.create_from_image(img)
	return _thumb


static func spacer(h: float = 0.0, expand: bool = false) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if expand:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c
