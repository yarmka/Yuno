class_name TrafficCarParts
extends RefCounted
## Section 3 (traffic cars): the loose body parts of an NPC car as SEPARATE nodes: front / rear bumper, hood and every side door.
## The traffic glb has ONE body mesh (a single connected shell), so the parts are cut out of it at load time with the same triangle carve that
## vehicles/CarDamage.gd uses for the BMW / Challenger (CarDamage._carve_part): the triangles whose centre is inside a box move into a new
## Node3D "Part_<name>" under the model's "Body" node (same materials, so colour / glass tint / stickers work, and the parts follow the body tilt).
## Door windows are carved with the door (glass triangles in the door box), so a door never leaves its window behind.
## The licence plates ride with their bumper.  The boxes below are in the glb's own model space (x sideways, y up, front = -Z).
## This section only makes the parts independent; section 4 (vehicles/traffic/TrafficCarBreak.gd) binds them to bullets / crashes / blasts.
##
## API:  TrafficCarParts.prepare(body_node, car_id)   (TrafficCar._ready calls it, the car must be in the scene tree)
##       TrafficCarParts.parts_of(body_node) -> Array[Node3D]   each node has meta "traffic_part" = {name, kind, mass, rest}
##       TrafficCarParts.restore(body_node)   every part visible again at its place (a recycled car / repair)
## The cut is made ONCE per car type: the cut meshes are cached and shared by every car of that type (no per-car cost).

const UNIT_BODY := AABB(Vector3(-1.0, 0.0, 0.0), Vector3(2.0, 1.0, 1.0))   # body units == model units (CarDamage._norm becomes the identity)
const SRC_BODY := "*ody_Body_0"   # "*ody": the minivan / sport meshes are named "minivan body_Body_0" (lowercase b)
const SRC_GLASS := "*ody_Glass_0"
const ORDER: Array[String] = ["BumperF", "BumperR", "Hood", "DoorL_F", "DoorR_F", "DoorL_R", "DoorR_R"]

# kind: "bumper" | "hood" | "door".  glass: the glass triangles in the box go with the part.  min / max: box in model space
# (gmin / gmax: the box for the glass, wider towards the middle of the car because the window sits inside the door skin).
const CFG := {
	"compact": {
		"BumperF": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, -9.0), "max": Vector3(9.0, 0.62, -1.36)},
		"BumperR": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, 1.22), "max": Vector3(9.0, 0.62, 9.0)},
		"Hood": {"kind": "hood", "mass": 22.0, "glass": false, "min": Vector3(-0.64, 0.70, -1.36), "max": Vector3(0.64, 9.0, -1.02)},
		"DoorL_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.58, 0.34, -1.05), "max": Vector3(9.0, 1.26, 0.27), "gmin": Vector3(0.36, 0.34, -1.05), "gmax": Vector3(9.0, 1.26, 0.27)},
		"DoorR_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.34, -1.05), "max": Vector3(-0.58, 1.26, 0.27), "gmin": Vector3(-9.0, 0.34, -1.05), "gmax": Vector3(-0.36, 1.26, 0.27)},
		"DoorL_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.58, 0.34, 0.27), "max": Vector3(9.0, 1.26, 1.02), "gmin": Vector3(0.36, 0.34, 0.27), "gmax": Vector3(9.0, 1.26, 1.02)},
		"DoorR_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.34, 0.27), "max": Vector3(-0.58, 1.26, 1.02), "gmin": Vector3(-9.0, 0.34, 0.27), "gmax": Vector3(-0.36, 1.26, 1.02)},
	},
	"coupe": {
		"BumperF": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, -9.0), "max": Vector3(9.0, 0.60, -1.78)},
		"BumperR": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, 1.74), "max": Vector3(9.0, 0.60, 9.0)},
		"Hood": {"kind": "hood", "mass": 22.0, "glass": false, "min": Vector3(-0.75, 0.62, -1.78), "max": Vector3(0.75, 9.0, -0.68)},
		"DoorL_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.68, 0.30, -0.85), "max": Vector3(9.0, 1.25, 0.55), "gmin": Vector3(0.42, 0.30, -0.85), "gmax": Vector3(9.0, 1.25, 0.55)},
		"DoorR_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.30, -0.85), "max": Vector3(-0.68, 1.25, 0.55), "gmin": Vector3(-9.0, 0.30, -0.85), "gmax": Vector3(-0.42, 1.25, 0.55)},
	},
	"hatchback": {
		"BumperF": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, -9.0), "max": Vector3(9.0, 0.62, -1.66)},
		"BumperR": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, 1.58), "max": Vector3(9.0, 0.62, 9.0)},
		"Hood": {"kind": "hood", "mass": 22.0, "glass": false, "min": Vector3(-0.70, 0.72, -1.66), "max": Vector3(0.70, 9.0, -0.95)},
		"DoorL_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.63, 0.34, -1.05), "max": Vector3(9.0, 1.29, 0.31), "gmin": Vector3(0.39, 0.34, -1.05), "gmax": Vector3(9.0, 1.29, 0.31)},
		"DoorR_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.34, -1.05), "max": Vector3(-0.63, 1.29, 0.31), "gmin": Vector3(-9.0, 0.34, -1.05), "gmax": Vector3(-0.39, 1.29, 0.31)},
		"DoorL_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.63, 0.34, 0.31), "max": Vector3(9.0, 1.29, 1.38), "gmin": Vector3(0.39, 0.34, 0.31), "gmax": Vector3(9.0, 1.29, 1.38)},
		"DoorR_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.34, 0.31), "max": Vector3(-0.63, 1.29, 1.38), "gmin": Vector3(-9.0, 0.34, 0.31), "gmax": Vector3(-0.39, 1.29, 1.38)},
	},
	"minivan": {
		"BumperF": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, -9.0), "max": Vector3(9.0, 0.70, -1.84)},
		"BumperR": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, 1.97), "max": Vector3(9.0, 0.70, 9.0)},
		"Hood": {"kind": "hood", "mass": 22.0, "glass": false, "min": Vector3(-0.75, 0.82, -1.84), "max": Vector3(0.75, 9.0, -1.39)},
		"DoorL_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.67, 0.36, -1.45), "max": Vector3(9.0, 1.65, -0.12), "gmin": Vector3(0.42, 0.36, -1.45), "gmax": Vector3(9.0, 1.65, -0.12)},
		"DoorR_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.36, -1.45), "max": Vector3(-0.67, 1.65, -0.12), "gmin": Vector3(-9.0, 0.36, -1.45), "gmax": Vector3(-0.42, 1.65, -0.12)},
		"DoorL_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.67, 0.36, -0.12), "max": Vector3(9.0, 1.65, 0.98), "gmin": Vector3(0.42, 0.36, -0.12), "gmax": Vector3(9.0, 1.65, 0.98)},
		"DoorR_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.36, -0.12), "max": Vector3(-0.67, 1.65, 0.98), "gmin": Vector3(-9.0, 0.36, -0.12), "gmax": Vector3(-0.42, 1.65, 0.98)},
	},
	"offroad": {
		"BumperF": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, -9.0), "max": Vector3(9.0, 0.75, -1.53)},
		"BumperR": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, 1.65), "max": Vector3(9.0, 0.75, 9.0)},
		"Hood": {"kind": "hood", "mass": 22.0, "glass": false, "min": Vector3(-0.78, 0.88, -1.53), "max": Vector3(0.78, 9.0, -0.36)},
		"DoorL_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.71, 0.40, -0.55), "max": Vector3(9.0, 1.51, 0.53), "gmin": Vector3(0.44, 0.40, -0.55), "gmax": Vector3(9.0, 1.51, 0.53)},
		"DoorR_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.40, -0.55), "max": Vector3(-0.71, 1.51, 0.53), "gmin": Vector3(-9.0, 0.40, -0.55), "gmax": Vector3(-0.44, 1.51, 0.53)},
		"DoorL_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.71, 0.40, 0.53), "max": Vector3(9.0, 1.51, 1.52), "gmin": Vector3(0.44, 0.40, 0.53), "gmax": Vector3(9.0, 1.51, 1.52)},
		"DoorR_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.40, 0.53), "max": Vector3(-0.71, 1.51, 1.52), "gmin": Vector3(-9.0, 0.40, 0.53), "gmax": Vector3(-0.44, 1.51, 1.52)},
	},
	"pickup": {
		"BumperF": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, -9.0), "max": Vector3(9.0, 0.80, -2.07)},
		"BumperR": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, 2.31), "max": Vector3(9.0, 0.80, 9.0)},
		"Hood": {"kind": "hood", "mass": 22.0, "glass": false, "min": Vector3(-0.83, 0.95, -2.07), "max": Vector3(0.83, 9.0, -1.18)},
		"DoorL_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.74, 0.40, -1.22), "max": Vector3(9.0, 1.63, 0.07), "gmin": Vector3(0.47, 0.40, -1.22), "gmax": Vector3(9.0, 1.63, 0.07)},
		"DoorR_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.40, -1.22), "max": Vector3(-0.74, 1.63, 0.07), "gmin": Vector3(-9.0, 0.40, -1.22), "gmax": Vector3(-0.47, 1.63, 0.07)},
		"DoorL_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.74, 0.40, 0.07), "max": Vector3(9.0, 1.63, 0.72), "gmin": Vector3(0.47, 0.40, 0.07), "gmax": Vector3(9.0, 1.63, 0.72)},
		"DoorR_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.40, 0.07), "max": Vector3(-0.74, 1.63, 0.72), "gmin": Vector3(-9.0, 0.40, 0.07), "gmax": Vector3(-0.47, 1.63, 0.72)},
	},
	"sedan": {
		"BumperF": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, -9.0), "max": Vector3(9.0, 0.62, -1.81)},
		"BumperR": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, 1.83), "max": Vector3(9.0, 0.62, 9.0)},
		"Hood": {"kind": "hood", "mass": 22.0, "glass": false, "min": Vector3(-0.78, 0.72, -1.81), "max": Vector3(0.78, 9.0, -0.84)},
		"DoorL_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.70, 0.34, -0.85), "max": Vector3(9.0, 1.27, 0.32), "gmin": Vector3(0.44, 0.34, -0.85), "gmax": Vector3(9.0, 1.27, 0.32)},
		"DoorR_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.34, -0.85), "max": Vector3(-0.70, 1.27, 0.32), "gmin": Vector3(-9.0, 0.34, -0.85), "gmax": Vector3(-0.44, 1.27, 0.32)},
		"DoorL_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.70, 0.34, 0.32), "max": Vector3(9.0, 1.27, 1.30), "gmin": Vector3(0.44, 0.34, 0.32), "gmax": Vector3(9.0, 1.27, 1.30)},
		"DoorR_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.34, 0.32), "max": Vector3(-0.70, 1.27, 1.30), "gmin": Vector3(-9.0, 0.34, 0.32), "gmax": Vector3(-0.44, 1.27, 1.30)},
	},
	"sport": {
		"BumperF": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, -9.0), "max": Vector3(9.0, 0.52, -1.74)},
		"BumperR": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, 1.49), "max": Vector3(9.0, 0.52, 9.0)},
		"Hood": {"kind": "hood", "mass": 22.0, "glass": false, "min": Vector3(-0.71, 0.55, -1.74), "max": Vector3(0.71, 9.0, -1.05)},
		"DoorL_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.64, 0.28, -0.95), "max": Vector3(9.0, 0.94, 0.40), "gmin": Vector3(0.40, 0.28, -0.95), "gmax": Vector3(9.0, 0.94, 0.40)},
		"DoorR_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.28, -0.95), "max": Vector3(-0.64, 0.94, 0.40), "gmin": Vector3(-9.0, 0.28, -0.95), "gmax": Vector3(-0.40, 0.94, 0.40)},
	},
	"suv": {
		"BumperF": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, -9.0), "max": Vector3(9.0, 0.78, -1.84)},
		"BumperR": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, 1.97), "max": Vector3(9.0, 0.78, 9.0)},
		"Hood": {"kind": "hood", "mass": 22.0, "glass": false, "min": Vector3(-0.83, 0.90, -1.84), "max": Vector3(0.83, 9.0, -0.94)},
		"DoorL_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.74, 0.40, -1.15), "max": Vector3(9.0, 1.64, 0.26), "gmin": Vector3(0.47, 0.40, -1.15), "gmax": Vector3(9.0, 1.64, 0.26)},
		"DoorR_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.40, -1.15), "max": Vector3(-0.74, 1.64, 0.26), "gmin": Vector3(-9.0, 0.40, -1.15), "gmax": Vector3(-0.47, 1.64, 0.26)},
		"DoorL_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.74, 0.40, 0.26), "max": Vector3(9.0, 1.64, 1.12), "gmin": Vector3(0.47, 0.40, 0.26), "gmax": Vector3(9.0, 1.64, 1.12)},
		"DoorR_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.40, 0.26), "max": Vector3(-0.74, 1.64, 1.12), "gmin": Vector3(-9.0, 0.40, 0.26), "gmax": Vector3(-0.47, 1.64, 1.12)},
	},
	"wagon": {
		"BumperF": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, -9.0), "max": Vector3(9.0, 0.62, -1.81)},
		"BumperR": {"kind": "bumper", "mass": 18.0, "glass": false, "min": Vector3(-9.0, -9.0, 1.85), "max": Vector3(9.0, 0.62, 9.0)},
		"Hood": {"kind": "hood", "mass": 22.0, "glass": false, "min": Vector3(-0.78, 0.72, -1.81), "max": Vector3(0.78, 9.0, -0.84)},
		"DoorL_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.70, 0.34, -1.05), "max": Vector3(9.0, 1.32, 0.27), "gmin": Vector3(0.44, 0.34, -1.05), "gmax": Vector3(9.0, 1.32, 0.27)},
		"DoorR_F": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.34, -1.05), "max": Vector3(-0.70, 1.32, 0.27), "gmin": Vector3(-9.0, 0.34, -1.05), "gmax": Vector3(-0.44, 1.32, 0.27)},
		"DoorL_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(0.70, 0.34, 0.27), "max": Vector3(9.0, 1.32, 1.14), "gmin": Vector3(0.44, 0.34, 0.27), "gmax": Vector3(9.0, 1.32, 1.14)},
		"DoorR_R": {"kind": "door", "mass": 26.0, "glass": true, "min": Vector3(-9.0, 0.34, 0.27), "max": Vector3(-0.70, 1.32, 1.14), "gmin": Vector3(-9.0, 0.34, 0.27), "gmax": Vector3(-0.44, 1.32, 1.14)},
	},
}

static var _cache: Dictionary = {}   # car id -> {"src": {node name: [mesh, visible, overrides]}, "parts": [{name, meta, kids: [{name, mesh, xf, layers, shadow, vend, ov}]}]}


static func has_parts(id: String) -> bool:
	return CFG.has(id)


## Cuts the parts out of the model (first car of this type) or builds them from the cache (every other car of the type).
static func prepare(body: Node3D, id: String) -> void:
	if body == null or not CFG.has(id):
		return
	if body.get_node_or_null("Part_BumperF") != null or body.get_node_or_null("Part_Hood") != null:
		return   # already prepared
	if not _cache.has(id):
		_cut(body, id)
	_build_from_cache(body, id)
	_attach_plates(body)


static func _cut(body: Node3D, id: String) -> void:
	var cfg: Dictionary = CFG[id]
	var srcs: Dictionary = {}
	for pat in [SRC_BODY, SRC_GLASS]:
		for n in body.find_children(pat, "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if mi != null:
				srcs[String(mi.name)] = mi
	var parts: Array = []
	var cut_nodes: Array = []
	for pname in ORDER:
		if not cfg.has(pname):
			continue
		var c: Dictionary = cfg[pname]
		var rules: Array = [{"src": SRC_BODY, "by": "tri", "min": c["min"], "max": c["max"]}]
		if bool(c.get("glass", false)):
			rules.append({"src": SRC_GLASS, "by": "tri", "min": c.get("gmin", c["min"]), "max": c.get("gmax", c["max"]), "min_nx": 0.75})
		CarDamage._carve_part(body, "Part_" + pname, rules, UNIT_BODY)
		var pn := body.get_node_or_null("Part_" + pname) as Node3D
		if pn != null:
			cut_nodes.append(pn)
	# what the cut left in the source meshes (the body with the holes)
	var keep: Dictionary = {}
	for nm in srcs:
		var mi: MeshInstance3D = srcs[nm]
		var ov: Array = []
		if mi.mesh != null:
			for s in mi.mesh.get_surface_count():
				ov.append(mi.get_surface_override_material(s))
		keep[nm] = [mi.mesh, mi.visible, ov]
	for pn in cut_nodes:
		var kids: Array = []
		for ch in pn.get_children():
			var m := ch as MeshInstance3D
			if m == null:
				continue
			var mov: Array = []
			for s in m.mesh.get_surface_count():
				mov.append(m.get_surface_override_material(s))
			kids.append({"name": String(m.name), "mesh": m.mesh, "xf": m.transform, "layers": m.layers, "shadow": m.cast_shadow,
				"vend": m.visibility_range_end, "ov": mov})
		var nm2 := String(pn.name).substr(5)
		var c2: Dictionary = cfg[nm2]
		parts.append({"name": nm2, "kind": String(c2["kind"]), "mass": float(c2["mass"]), "kids": kids})
		body.remove_child(pn)   # the cache owns the data now; _build_from_cache makes the real nodes (also for this first car)
		pn.free()
	_cache[id] = {"src": keep, "parts": parts}


static func _build_from_cache(body: Node3D, id: String) -> void:
	var data: Dictionary = _cache[id]
	var keep: Dictionary = data["src"]
	for pat in [SRC_BODY, SRC_GLASS]:
		for n in body.find_children(pat, "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if mi == null or not keep.has(String(mi.name)):
				continue
			var k: Array = keep[String(mi.name)]
			mi.mesh = k[0]
			mi.visible = bool(k[1])
			var ov: Array = k[2]
			for i in ov.size():
				mi.set_surface_override_material(i, ov[i])
	for p in data["parts"]:
		var pn := Node3D.new()
		pn.name = "Part_" + String(p["name"])
		body.add_child(pn)
		for e in p["kids"]:
			var m := MeshInstance3D.new()
			m.name = String(e["name"])
			m.mesh = e["mesh"]
			var ov2: Array = e["ov"]
			for i in ov2.size():
				m.set_surface_override_material(i, ov2[i])
			m.transform = e["xf"]
			m.layers = int(e["layers"])
			m.cast_shadow = e["shadow"]
			m.visibility_range_end = float(e["vend"])
			pn.add_child(m)
		pn.set_meta("traffic_part", {"name": String(p["name"]), "kind": String(p["kind"]), "mass": float(p["mass"]), "rest": pn.transform})


## the licence plates ride with their bumper (front = -Z)
static func _attach_plates(body: Node3D) -> void:
	var pairs := {"LicensePlate_Front": "Part_BumperF", "LicensePlate_Rear": "Part_BumperR"}
	for pl in pairs:
		var plate := body.find_child(pl, true, false) as Node3D
		var part := body.get_node_or_null(String(pairs[pl])) as Node3D
		if plate != null and part != null and plate.get_parent() != part:
			plate.reparent(part, true)


static func parts_of(body: Node3D) -> Array[Node3D]:
	var out: Array[Node3D] = []
	if body == null:
		return out
	for ch in body.get_children():
		if ch is Node3D and ch.has_meta("traffic_part"):
			out.append(ch)
	return out


## every part visible again at its rest place
static func restore(body: Node3D) -> void:
	for pn in parts_of(body):
		var d: Dictionary = pn.get_meta("traffic_part")
		pn.visible = true
		pn.transform = d["rest"]
