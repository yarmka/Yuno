extends Node3D
## الثوابت والمتغيرات والإشارات المشتركة

const MineSites = preload("res://world/maps/MineSites.gd")
const MineState = preload("res://world/maps/MineState.gd")
const MineVeins = preload("res://world/maps/MineVeins.gd")
const MineGear = preload("res://world/maps/MineGear.gd")
const MineBagHud = preload("res://world/maps/MineBagHud.gd")
const ROCK_SHADER: Shader = preload("res://world/maps/mine_rock.gdshader")

const TEX_OUT: String = "res://assets/mine/mossy_rock_diff_1k.webp"        # outside of the tunnel (rock with greenery)
const TEX_IN: String = "res://assets/mine/rock_boulder_dry_diff_1k.webp"   # inside of the tunnel + room (dry rock)

var map: Node = null
var preview: bool = false

var _mat: StandardMaterial3D
var _o := Vector3.ZERO     # mouth (floor)
var _d := Vector3.FORWARD  # horizontal direction into the mountain
var _pr := Vector3.RIGHT   # horizontal sideways direction
var _acc: MeshAcc          # inside surfaces (dark cave shader)
var _ext: MeshAcc          # outside surfaces of the portal block (normal sunlit material)
var _tex: Texture2D       # inside rock texture
var _tex_out: Texture2D   # outside mossy rock texture
var _noise: FastNoiseLite   # irregular rock surface (tunnel walls / outer mound)
var _caves: Array = []     # per cave: {id, mouth, dir, pr, room, len, hw} for the "is the player inside" test
var _scan_timer: float = 0.0
var _target_dark: float = 0.0
var _gear: Node
var _cave_idx: int = 0
var _rng := RandomNumberGenerator.new()
var _wood: MeshAcc      # dark timber (posts, beams, frames): visible + collision
var _plank: MeshAcc     # light planks (canopy, sign, crates, hut walls): visible + collision
var _sleep: MeshAcc     # rail sleepers (timber, no collision)
var _iron: MeshAcc      # rails, cart, lantern cases, pickaxe heads (no collision)
var _glow: MeshAcc      # lantern glass (emissive)
var _ore: MeshAcc       # ore chunks in the carts / on the signs (colour of the cave's ore)
var _lumps: LumpAcc     # outside rocks + small rocks inside
var _rock_mat: StandardMaterial3D
var _wood_mat: StandardMaterial3D
var _plank_mat: StandardMaterial3D
var _iron_mat: StandardMaterial3D
var _glow_mat: StandardMaterial3D
var _last_found: String = "~"


## Collects non-indexed triangles with flat normals and box-projected UVs.
class MeshAcc:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()

	## One triangle; `want` = the side that must be visible (Godot: clockwise = front, so the visible normal is -cross).
	func tri(a: Vector3, b: Vector3, c: Vector3, want: Vector3) -> void:
		var cr: Vector3 = (b - a).cross(c - a)
		if cr.length_squared() < 1.0e-8:
			return
		if (-cr).dot(want) < 0.0:
			var t: Vector3 = b
			b = c
			c = t
		for p in [a, b, c]:
			v.append(p)
			n.append(want)
			uv.append(_proj(p, want))

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, want: Vector3) -> void:
		tri(a, b, c, want)
		tri(a, c, d, want)

	## One triangle with per-vertex normals and UVs (smooth shading). The winding is fixed so the face looks along the averaged normal.
	func tri_n(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
		var cr: Vector3 = (b - a).cross(c - a)
		if cr.length_squared() < 1.0e-10:
			return
		if (-cr).dot(na + nb + nc) < 0.0:
			var tp: Vector3 = b
			b = c
			c = tp
			var tn: Vector3 = nb
			nb = nc
			nc = tn
			var tu: Vector2 = ub
			ub = uc
			uc = tu
		v.append(a)
		v.append(b)
		v.append(c)
		n.append(na)
		n.append(nb)
		n.append(nc)
		uv.append(ua)
		uv.append(ub)
		uv.append(uc)

	## Smooth surface through rings of equal point count (ring i = a slice along the tunnel). refs[i] = a point on the inner side of ring i:
	## the normals point away from it (outward = true) or towards it (outward = false). UV = distance along the surface * uv_scale.
	func grid(rings: Array, refs: PackedVector3Array, outward: bool, uv_scale: float) -> void:
		var rows: int = rings.size()
		if rows < 2:
			return
		var cols: int = (rings[0] as PackedVector3Array).size()
		var nrm: Array = []
		var uvs: Array = []
		var u_acc: float = 0.0
		for i in range(rows):
			var ring: PackedVector3Array = rings[i]
			var rn := PackedVector3Array()
			var ru := PackedVector2Array()
			rn.resize(cols)
			ru.resize(cols)
			if i > 0:
				var prev: PackedVector3Array = rings[i - 1]
				var sd: float = 0.0
				for k in range(cols):
					sd += (ring[k] - prev[k]).length()
				u_acc += sd / float(cols)
			var vlen: float = 0.0
			var ip: int = maxi(i - 1, 0)
			var inx: int = mini(i + 1, rows - 1)
			var rp: PackedVector3Array = rings[ip]
			var rx: PackedVector3Array = rings[inx]
			for k in range(cols):
				if k > 0:
					vlen += (ring[k] - ring[k - 1]).length()
				var dk: Vector3 = ring[mini(k + 1, cols - 1)] - ring[maxi(k - 1, 0)]
				var di: Vector3 = rx[k] - rp[k]
				var nv: Vector3 = dk.cross(di)
				if nv.length_squared() < 1.0e-10:
					nv = (ring[k] - refs[i])
					if not outward:
						nv = -nv
				nv = nv.normalized()
				if (nv.dot(ring[k] - refs[i]) > 0.0) != outward:
					nv = -nv
				rn[k] = nv
				ru[k] = Vector2(u_acc, vlen) * uv_scale
			nrm.append(rn)
			uvs.append(ru)
		for i in range(rows - 1):
			var r0: PackedVector3Array = rings[i]
			var r1: PackedVector3Array = rings[i + 1]
			var n0: PackedVector3Array = nrm[i]
			var n1: PackedVector3Array = nrm[i + 1]
			var u0: PackedVector2Array = uvs[i]
			var u1: PackedVector2Array = uvs[i + 1]
			for k in range(cols - 1):
				tri_n(r0[k], r1[k], r1[k + 1], n0[k], n1[k], n1[k + 1], u0[k], u1[k], u1[k + 1])
				tri_n(r0[k], r1[k + 1], r0[k + 1], n0[k], n1[k + 1], n0[k + 1], u0[k], u1[k + 1], u0[k + 1])

	## Box with centre c and the three HALF-extent vectors ex, ey, ez (they may be tilted, they only have to be perpendicular).
	func box(c: Vector3, ex: Vector3, ey: Vector3, ez: Vector3) -> void:
		var axes: Array[Vector3] = [ex, ey, ez]
		for a in range(3):
			var b: int = (a + 1) % 3
			var d: int = (a + 2) % 3
			for sg in [-1.0, 1.0]:
				var base: Vector3 = c + axes[a] * sg
				var nrm: Vector3 = axes[a].normalized() * sg
				quad(base - axes[b] - axes[d], base + axes[b] - axes[d], base + axes[b] + axes[d], base - axes[b] + axes[d], nrm)

	func _proj(p: Vector3, nrm: Vector3) -> Vector2:
		var k: float = 1.0 / 4.0
		var ax: float = absf(nrm.x)
		var ay: float = absf(nrm.y)
		var az: float = absf(nrm.z)
		if ay >= ax and ay >= az:
			return Vector2(p.x, p.z) * k
		if ax >= az:
			return Vector2(p.z, p.y) * k
		return Vector2(p.x, p.y) * k


## Chunky rounded rocks (stylised stones with moss on top). Each lump is a displaced sphere with smooth normals and vertex colours;
## `collide` lumps also keep their points so the builder can give them a convex collision shape.
class LumpAcc:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()
	var hulls: Array = []

	static func _radius(d: Vector3, sd: float) -> float:
		return 1.0 + 0.17 * sin(d.x * 3.3 + sd) * sin(d.z * 2.9 + sd * 1.7) + 0.10 * sin(d.y * 4.7 + sd * 2.3) + 0.06 * sin((d.x + d.z) * 6.1 + sd * 0.6)

	func add(center: Vector3, rx: float, ry: float, rz: float, yaw: float, sd: float, collide: bool, bright: float) -> void:
		var rings: int = 6
		var segs: int = 10
		var bas := Basis(Vector3.UP, yaw)
		var dirs: Array[Vector3] = [Vector3.UP]
		for i in range(1, rings):
			var ph: float = PI * float(i) / float(rings)
			for j in range(segs):
				var th: float = TAU * float(j) / float(segs)
				dirs.append(Vector3(sin(ph) * cos(th), cos(ph), sin(ph) * sin(th)))
		dirs.append(Vector3.DOWN)
		var base: int = v.size()
		var pts := PackedVector3Array()
		for d in dirs:
			var rr: float = _radius(d, sd)
			var lp := Vector3(d.x * rx, d.y * ry, d.z * rz) * rr
			lp.y = maxf(lp.y, -ry * 0.6)
			var wp: Vector3 = center + bas * lp
			v.append(wp)
			pts.append(wp)
		var tris: Array = []
		for j in range(segs):
			tris.append([0, 1 + j, 1 + (j + 1) % segs])
		for i in range(rings - 2):
			var ra: int = 1 + i * segs
			var rb: int = 1 + (i + 1) * segs
			for j in range(segs):
				var a0: int = ra + j
				var a1: int = ra + (j + 1) % segs
				var b0: int = rb + j
				var b1: int = rb + (j + 1) % segs
				tris.append([a0, b0, b1])
				tris.append([a0, b1, a1])
		var last: int = 1 + (rings - 1) * segs
		var rl: int = 1 + (rings - 2) * segs
		for j in range(segs):
			tris.append([last, rl + (j + 1) % segs, rl + j])
		var nn := PackedVector3Array()
		nn.resize(dirs.size())
		for tr in tris:
			var ia: int = int(tr[0])
			var ib: int = int(tr[1])
			var ic: int = int(tr[2])
			var pa: Vector3 = v[base + ia]
			var pb: Vector3 = v[base + ib]
			var pc: Vector3 = v[base + ic]
			var cr: Vector3 = (pb - pa).cross(pc - pa)
			var outward: Vector3 = (pa + pb + pc) / 3.0 - center
			if (-cr).dot(outward) < 0.0:
				var tmp: int = ib
				ib = ic
				ic = tmp
				cr = -cr
			nn[ia] += -cr
			nn[ib] += -cr
			nn[ic] += -cr
			idx.append(base + ia)
			idx.append(base + ib)
			idx.append(base + ic)
		var g: float = (0.70 + 0.22 * fposmod(sin(sd * 12.9898) * 43758.5, 1.0)) * bright
		for k in range(dirs.size()):
			var nrm: Vector3 = nn[k].normalized()
			n.append(nrm)
			var col := Color(g * 0.96, g, g * 0.97)
			var moss: float = smoothstep(0.50, 0.88, nrm.y) * 0.85
			col = col.lerp(Color(0.52, 0.76, 0.36), moss)
			c.append(col)
			var p3: Vector3 = v[base + k]
			var ax: float = absf(nrm.x)
			var ay: float = absf(nrm.y)
			var az: float = absf(nrm.z)
			if ay >= ax and ay >= az:
				uv.append(Vector2(p3.x, p3.z) * 0.25)
			elif ax >= az:
				uv.append(Vector2(p3.z, p3.y) * 0.25)
			else:
				uv.append(Vector2(p3.x, p3.y) * 0.25)
		if collide:
			hulls.append(pts)


## Section 3 (world separation): no car goes into a mine. A thin invisible wall closes each tunnel mouth, but only for CARS:
## it lives on physics layer 5 (value 16) which only the car chassis (Car.gd, collision_mask 1 | 16) looks at; the player, bullets, the
## helicopter and everything else ignore it.
const CAR_BLOCK_LAYER: int = 16
