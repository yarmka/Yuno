extends "res://weapons/HitBox.gd"
## Hit zones of a citizen (head / chest / abdomen / arm / leg, each its own shape, layer 2 like the remote players' HitBox).
## WeaponController finds `npc_hit` on the collider the aim ray hits and calls it with the zone and the damage of that zone.
## The shapes follow the citizen's position and facing (they are children of the NpcActor), sizes scale with the citizen's height.

var npc: Node                 # the NpcActor
var height_scale: float = 1.0 # citizen height / 1.8 m


func _ready() -> void:
	super._ready()
	for c in get_children():
		var cs := c as CollisionShape3D
		if cs != null:
			cs.position.y *= height_scale


## Called by WeaponController for a bullet that hit zone `zone` (damage already multiplied for the weapon).
func npc_hit(zone: String, dmg: float, dir: Vector3, pos: Vector3) -> void:
	if npc != null and is_instance_valid(npc) and npc.has_method("apply_hit"):
		npc.set("credit_peer", npc.multiplayer.get_unique_id() if npc.multiplayer.multiplayer_peer != null else 1)   # my bullet (a guest's puppet citizen: the host re-sets it in LanNet._npc_hit)
		npc.call("apply_hit", zone, dmg, dir, pos)
		if not bool(npc.get("puppet")):
			var w: WantedSystem = WantedSystem.of(npc)   # shooting a citizen is a crime (1 star)
			if w != null:
				w.report("hit_citizen")


## Blasts / anything else that only knows take_damage.
func take_damage(amount: float, _hit_dir: Vector3 = Vector3.ZERO) -> void:
	npc_hit("chest", amount, Vector3.ZERO, global_position + Vector3.UP * 1.2)


func set_alive(on: bool) -> void:
	collision_layer = LAYER if on else 0
