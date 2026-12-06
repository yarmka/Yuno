extends RefCounted
## App icons + wallpaper of the in-game phone, drawn in code (no image files needed).
## Every icon is a squircle (Android 15 look) with a soft diagonal gradient, a top gloss, a thin rim and one or two
## white / coloured glyph layers with a small drop shadow. Textures are generated once and cached.
## Use through:  const PhoneIcons = preload("res://ui/PhoneIcons.gd")
##   PhoneIcons.icon("maps")  -> Texture2D          PhoneIcons.title("maps") -> "الخريطة"
##   PhoneIcons.wallpaper()   -> Texture2D          PhoneIcons.all_ids()     -> every app id

const Icons = preload("res://ui/Icons.gd")

const ICON_SIZE: int = 128

## id -> {title, c1 (top-left colour), c2 (bottom-right colour), layers: [{g: glyph id, scale, dx, dy, color}]}
## dx / dy are fractions of the icon size.
const DEFS: Dictionary = {
	"maps": {"title": "الخريطة", "c1": Color(0.20, 0.78, 0.60), "c2": Color(0.09, 0.45, 0.80),
		"layers": [{"g": "pin", "scale": 0.60, "dy": -0.01}]},
	"call": {"title": "الاتصال", "c1": Color(0.28, 0.84, 0.46), "c2": Color(0.06, 0.55, 0.32),
		"layers": [{"g": "phone", "scale": 0.56}]},
	"messages": {"title": "الرسائل", "c1": Color(0.36, 0.66, 1.00), "c2": Color(0.17, 0.36, 0.92),
		"layers": [{"g": "chat", "scale": 0.56}]},
	"ride": {"title": "طلب مركبة", "c1": Color(0.17, 0.18, 0.22), "c2": Color(0.03, 0.03, 0.05),
		"layers": [{"g": "car", "scale": 0.62, "color": Color(1.0, 0.80, 0.22)}]},
	"military": {"title": "المعدات العسكرية", "c1": Color(0.30, 0.38, 0.17), "c2": Color(0.05, 0.08, 0.04),
		"layers": [{"g": "drone", "scale": 0.62, "color": Color(0.80, 0.93, 0.50)}]},
	"weather": {"title": "الطقس", "c1": Color(0.34, 0.74, 1.00), "c2": Color(0.10, 0.38, 0.86),
		"layers": [
			{"g": "sun", "scale": 0.50, "dx": -0.13, "dy": -0.14, "color": Color(1.0, 0.82, 0.25)},
			{"g": "cloud", "scale": 0.64, "dx": 0.05, "dy": 0.10, "color": Color(1, 1, 1)}]},
	"browser": {"title": "المتصفح", "c1": Color(0.30, 0.56, 1.00), "c2": Color(0.14, 0.28, 0.80),
		"layers": [{"g": "globe", "scale": 0.60}]},
	"camera": {"title": "الكاميرا", "c1": Color(0.32, 0.34, 0.40), "c2": Color(0.09, 0.10, 0.13),
		"layers": [{"g": "camera", "scale": 0.58}]},
	"gallery": {"title": "الصور", "c1": Color(1.00, 0.72, 0.30), "c2": Color(0.93, 0.28, 0.45),
		"layers": [{"g": "image", "scale": 0.58}]},
	"music": {"title": "الموسيقى", "c1": Color(1.00, 0.42, 0.52), "c2": Color(0.78, 0.12, 0.38),
		"layers": [{"g": "music", "scale": 0.56}]},
	"calendar": {"title": "التقويم", "c1": Color(0.99, 0.99, 1.00), "c2": Color(0.84, 0.87, 0.93),
		"layers": [{"g": "calendar", "scale": 0.58, "color": Color(0.90, 0.24, 0.26)}]},
	"clock": {"title": "الساعة", "c1": Color(0.24, 0.26, 0.32), "c2": Color(0.07, 0.08, 0.11),
		"layers": [{"g": "clock", "scale": 0.62}]},
	"files": {"title": "الملفات", "c1": Color(1.00, 0.80, 0.30), "c2": Color(0.95, 0.52, 0.10),
		"layers": [{"g": "folder", "scale": 0.58}]},
	"store": {"title": "المتجر", "c1": Color(0.22, 0.78, 0.86), "c2": Color(0.12, 0.40, 0.88),
		"layers": [{"g": "store", "scale": 0.56}]},
	"sell": {"title": "بيع الخامات", "c1": Color(0.98, 0.72, 0.20), "c2": Color(0.62, 0.30, 0.06),
		"layers": [{"g": "pickaxe", "scale": 0.60}]},
	"settings": {"title": "الإعدادات", "c1": Color(0.58, 0.64, 0.74), "c2": Color(0.28, 0.33, 0.42),
		"layers": [{"g": "gear", "scale": 0.62}]},
}

const ORDER: Array[String] = ["maps", "call", "messages", "ride", "military", "weather", "browser", "camera", "gallery",
	"music", "calendar", "clock", "files", "store", "sell", "settings"]

static var _cache: Dictionary = {}
static var _wall: Texture2D


static func all_ids() -> Array[String]:
	return ORDER


static func title(id: String) -> String:
	return String((DEFS.get(id, {}) as Dictionary).get("title", id))


## Main colour of an app (used for buttons / headers inside the app).
static func accent(id: String) -> Color:
	var d: Dictionary = DEFS.get(id, {})
	if d.is_empty():
		return Color(0.35, 0.60, 1.0)
	return (d["c1"] as Color).lerp(d["c2"] as Color, 0.4)


static func icon(id: String) -> Texture2D:
	if _cache.has(id):
		return _cache[id]
	var tex: Texture2D = null
	if DEFS.has(id):
		tex = _build_icon(id, ICON_SIZE)
	_cache[id] = tex
	return tex


# ------------------------------------------------------------------ icon drawing
static func _glyph(id: String, px: int) -> Image:
	var path: String = String(Icons.PATHS.get(id, ""))
	if path.is_empty():
		return null
	var svg := "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' width='24' height='24'><path fill='#ffffff' d='%s'/></svg>" % path
	var img := Image.new()
	var r: Variant = img.load_svg_from_string(svg, float(px) / 24.0)
	if r is Image:
		img = r
	if img.is_empty():
		return null
	img.convert(Image.FORMAT_RGBA8)
	return img


static func _tinted(src: Image, col: Color, alpha_mul: float) -> Image:
	var out: Image = src.duplicate()
	for y in range(out.get_height()):
		for x in range(out.get_width()):
			var a: float = out.get_pixel(x, y).a
			out.set_pixel(x, y, Color(col.r, col.g, col.b, a * col.a * alpha_mul))
	return out


static func _build_icon(id: String, n: int) -> Texture2D:
	var def: Dictionary = DEFS[id]
	var c1: Color = def["c1"]
	var c2: Color = def["c2"]
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var half: float = float(n) * 0.5
	var expo: float = 5.0 # squircle (superellipse) exponent
	for y in range(n):
		var ny: float = (float(y) + 0.5 - half) / half
		var ty: float = (ny + 1.0) * 0.5
		for x in range(n):
			var nx: float = (float(x) + 0.5 - half) / half
			var r: float = pow(pow(absf(nx), expo) + pow(absf(ny), expo), 1.0 / expo)
			var inside: float = (1.0 - r) * half # pixels between this pixel and the edge
			var a: float = clampf(inside, 0.0, 1.0)
			if a <= 0.0:
				continue
			var t: float = clampf((nx + ny) * 0.25 + 0.5, 0.0, 1.0)
			var col: Color = c1.lerp(c2, t)
			col = col.lerp(Color.WHITE, 0.17 * (1.0 - smoothstep(0.0, 0.62, ty))) # top gloss
			col = col.lerp(Color.BLACK, 0.12 * smoothstep(0.72, 1.0, ty))           # bottom shade
			var rim: float = clampf(1.0 - absf(inside - 1.8) / 1.8, 0.0, 1.0) * 0.10
			col = col.lerp(Color.WHITE, rim)
			col.a = a
			img.set_pixel(x, y, col)
	for layer in (def["layers"] as Array):
		var l: Dictionary = layer
		var side: int = int(float(n) * float(l.get("scale", 0.56)))
		var glyph: Image = _glyph(String(l["g"]), side)
		if glyph == null:
			continue
		var col: Color = l.get("color", Color.WHITE)
		var pos := Vector2i(
			int(half - float(glyph.get_width()) * 0.5 + float(l.get("dx", 0.0)) * float(n)),
			int(half - float(glyph.get_height()) * 0.5 + float(l.get("dy", 0.0)) * float(n)))
		var shadow: Image = _tinted(glyph, Color.BLACK, 0.30)
		img.blend_rect(shadow, Rect2i(Vector2i.ZERO, shadow.get_size()), pos + Vector2i(0, maxi(1, n / 48)))
		var fg: Image = _tinted(glyph, col, 1.0)
		img.blend_rect(fg, Rect2i(Vector2i.ZERO, fg.get_size()), pos)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------------ wallpaper
## Soft dusk gradient with three blurred colour glows (small image, the GPU smooths it when stretched).
static func wallpaper() -> Texture2D:
	if _wall != null:
		return _wall
	var w: int = 96
	var h: int = 208
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var top := Color(0.07, 0.10, 0.27)
	var bottom := Color(0.22, 0.08, 0.30)
	var glows: Array = [
		[Vector2(0.88, 0.12), 0.55, Color(0.10, 0.58, 0.78), 0.60],
		[Vector2(0.08, 0.88), 0.55, Color(0.90, 0.30, 0.55), 0.48],
		[Vector2(0.50, 0.48), 0.45, Color(0.34, 0.28, 0.88), 0.30],
	]
	for y in range(h):
		var fy: float = float(y) / float(h - 1)
		for x in range(w):
			var fx: float = float(x) / float(w - 1)
			var col: Color = top.lerp(bottom, fy)
			for g in glows:
				var c: Vector2 = g[0]
				var dx: float = (fx - c.x) * 0.46 # the phone is narrow: keep the glows round
				var dy: float = fy - c.y
				var k: float = exp(-2.0 * (dx * dx + dy * dy) / (float(g[1]) * float(g[1]) * 0.5))
				col = col.lerp(g[2] as Color, k * float(g[3]))
			img.set_pixel(x, y, col)
	_wall = ImageTexture.create_from_image(img)
	return _wall
