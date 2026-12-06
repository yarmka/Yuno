extends RefCounted
## Mining caves of the Forest map (Mountain Forest) — DATA ONLY (section 1 of the mining feature).
## The positions are chosen by world/maps/MountainForest.gd (_setup_mines): the whole map is scanned for open, flat ground away from roads, water,
## spawns and buildings. The scan only reads noise + fixed numbers, so every LAN player gets exactly the same caves.
##
## Use:  const MineSites = preload("res://world/maps/MineSites.gd")
##   MineSites.SPOTS          the 8 caves (id, kind); the place is found at start-up
##   MineSites.KINDS[kind]    name (Arabic), price per piece (riyal, used by the sell app later), colour
##   the resolved caves come from  map.mine_sites()  (see MountainForest.gd)
##
## Cave shape (metres): a straight tunnel from the mouth into an earth mound, ending in a round room.
## Section 2 of the redesign: the caves stand on OPEN, FLAT ground (MountainForest._setup_mines scans the whole map), the mouth is at ground level,
## a levelled yard lies in front of the portal and a gentle mound (MOUND_*) gives the rock cover over the tunnel and the room.

const TUNNEL_LEN: float = 22.0    # length of the entrance tunnel (shorter than before: the mound is small and gentle)
const TUNNEL_W: float = 4.2       # inner width of the tunnel
const TUNNEL_H: float = 4.6       # inner height of the tunnel
const ROOM_R: float = 8.0         # radius of the end room
const ROOM_H: float = 6.5         # height of the end room

# --- the mound over the cave and the yard in front (section 2) ---
const MOUND_H_TUNNEL: float = 7.2   # height of the mound above the cave floor over the tunnel (arch top 4.6 + portal roof 1.4 + cover)
const MOUND_H_ROOM: float = 8.4     # height over the end room (ceiling 6.5 + about 1.9 of cover)
const MOUND_RAMP: float = 26.0      # metres from the mouth over which the mound rises to full height (gentle, no wall)
const MOUND_FALL: float = 28.0      # width of the outer slope of the mound (it blends into the ground over this distance)
const MOUND_CORE_T: float = 6.5     # half width of the flat top over the tunnel (>= half of the portal block)
const MOUND_CORE_R: float = 11.5    # half width of the flat top over the end room (room radius 8 + 3.5)
const YARD_HALF_W: float = 9.0      # half width of the levelled yard in front of the portal
const YARD_BLEND: float = 14.0      # the yard blends into the surrounding ground over this distance (gradual, no wall)

# --- entrance (section 2): a rock portal block that sticks out of the slope, a flat yard in front, the tunnel inside it ---
const SHELL_PAD: float = 3.4      # rock beside the tunnel wall (the portal block is TUNNEL_W + 2 x this wide)
const SHELL_ROOF: float = 1.4     # rock above the tunnel top inside the portal block
const FRONT: float = 3.5          # how far the portal block sticks out in front of the mouth point
const YARD_LEN: float = 8.0       # flat ground in front of the portal (the ground is levelled to the cave floor)
const ARCH_WALL: float = 2.4      # height of the straight tunnel walls; the arch starts there
const ARCH_STEPS: int = 14        # pieces of the arch (smoother, rounder tunnel)
const ROOM_SEGS: int = 24         # sides of the round end room
const UV_TILE: float = 4.0        # metres per rock texture tile

# --- ore veins in the end room (section 5; built by world/maps/MineVeins.gd) ---
const VEIN_GATE: float = 0.75     # radians on each side of the tunnel mouth (in the room ring) kept free of veins
const VEIN_Y_MIN: float = 0.8     # lowest vein centre above the room floor (m)
const VEIN_Y_MAX: float = 3.4     # highest vein centre (the pickaxe reaches about 3.6 m from the chest)

## Per ore kind: Arabic name, base price of one piece (riyal; edited in the sell app section), colour for icons / veins.
const KINDS := {
	"gold": {"name": "ذهب", "price": 50, "color": Color(1.0, 0.80, 0.18)},
	"iron": {"name": "حديد", "price": 25, "color": Color(0.70, 0.74, 0.80)},
	"coal": {"name": "فحم", "price": 10, "color": Color(0.16, 0.16, 0.18)},
}

## Per ore kind, the veins of its cave's room (section 5):
##   count = veins in the room, hits = pickaxe hits to break one, drop_min / drop_max = pieces dropped when it breaks,
##   respawn = seconds until the broken vein is back.   (Balance, section 11: money per hit coal ~7.5 < iron ~10 < gold ~15; a full bag of 30 = coal 300 / iron 750 / gold 1500 riyal, against a wood wall 20, an RPG rocket 100, a kill 50.)
const VEINS := {
	"coal": {"count": 12, "hits": 4, "drop_min": 2, "drop_max": 4, "respawn": 90.0},
	"iron": {"count": 10, "hits": 6, "drop_min": 2, "drop_max": 3, "respawn": 150.0},
	"gold": {"count": 7, "hits": 8, "drop_min": 2, "drop_max": 3, "respawn": 240.0},
}

## The 8 caves: 2 gold (rare), 3 iron, 3 coal. Their POSITIONS are not written here any more: MountainForest._setup_mines scans the map for open,
## flat ground and gives the caves farthest from the middle of the valley the rarest ore (the list order = gold, gold, iron, iron, iron, coal, coal, coal).
const SPOTS = [
	{"id": "gold_1", "kind": "gold"},
	{"id": "gold_2", "kind": "gold"},
	{"id": "iron_1", "kind": "iron"},
	{"id": "iron_2", "kind": "iron"},
	{"id": "iron_3", "kind": "iron"},
	{"id": "coal_1", "kind": "coal"},
	{"id": "coal_2", "kind": "coal"},
	{"id": "coal_3", "kind": "coal"},
]


static func kind_name(kind: String) -> String:
	return String(KINDS.get(kind, {}).get("name", kind))


static func price(kind: String) -> int:
	return int(KINDS.get(kind, {}).get("price", 0))
