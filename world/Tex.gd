extends RefCounted
## Procedural textures (no image files needed). Use: Tex.material("stone", color)

static var _cache: Dictionary = {}

const PRESETS := {
	"grass": {"size": Vector2i(512, 512), "freq": 0.03, "oct": 5, "c1": Color(0.2, 0.45, 0.18), "c2": Color(0.55, 0.82, 0.38), "bump": 1.5},
	"stone": {"size": Vector2i(256, 256), "freq": 0.025, "oct": 4, "c1": Color(0.55, 0.55, 0.55), "c2": Color(1, 1, 1), "bump": 4.0},
	"sand": {"size": Vector2i(256, 256), "freq": 0.06, "oct": 4, "c1": Color(0.82, 0.82, 0.82), "c2": Color(1, 1, 1), "bump": 1.2},
	"wood": {"size": Vector2i(128, 512), "freq": 0.03, "oct": 3, "c1": Color(0.6, 0.6, 0.6), "c2": Color(1, 1, 1), "bump": 3.0},
}


static func _tex(kind: String, normal: bool) -> NoiseTexture2D:
	var key := "%s_%s" % [kind, normal]
	if _cache.has(key):
		return _cache[key]
	var p: Dictionary = PRESETS[kind]
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = p["freq"]
	n.fractal_octaves = p["oct"]
	var t := NoiseTexture2D.new()
	t.width = (p["size"] as Vector2i).x
	t.height = (p["size"] as Vector2i).y
	t.seamless = true
	t.noise = n
	if normal:
		t.as_normal_map = true
		t.bump_strength = p["bump"]
	else:
		var g := Gradient.new()
		g.colors = PackedColorArray([p["c1"], p["c2"]])
		g.offsets = PackedFloat32Array([0.25, 0.75])
		t.color_ramp = g
	_cache[key] = t
	return t


static func material(kind: String, tint: Color = Color.WHITE, rough: float = 0.85, tex_scale: float = 0.25) -> StandardMaterial3D:
	var key := "m_%s_%s_%s_%s" % [kind, tint.to_html(), rough, tex_scale]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.albedo_texture = _tex(kind, false)
	m.normal_enabled = true
	m.normal_texture = _tex(kind, true)
	m.roughness = rough
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(tex_scale, tex_scale, tex_scale)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_cache[key] = m
	return m
