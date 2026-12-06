extends "res://world/maps/mine/MineProps.gd"
## Builds the real mining caves of the Forest map (section 2): portal block + flat yard, tunnel, round end room, all with collision.
## Added by MountainForest.gd (_build_mines). It reads the caves from  map.mine_sites()  (see MineSites.gd / MountainForest._setup_mines).
##
## Per cave (everything is generated in code, no .tscn):
##   Cave_<id>  (Node3D)  meta: mine_id, kind, mouth, dir, room
##     Mesh   (MeshInstance3D)  rock walls / floor / ceiling, textured with assets/mine/rock_face_03_diff_1k.webp (grey if the file is missing)
##     Body   (StaticBody3D, meta surface = "concrete" = bare rock footsteps)  one concave shape of the whole mesh
## The terrain around the mouth is levelled and its cells over the tunnel are removed by MountainForest._carve_mines().
## Local frame of a cave: t = metres along the tunnel (0 = mouth, into the mountain), u = sideways, y = up from the cave floor.
## The tunnel starts at t = -FRONT (inside the portal block) and ends at t = tunnel_len where the room begins.
##
## Section 3 (darkness + lamp):
##   * the inside (tunnel, cap, room) uses world/maps/mine_rock.gdshader: no sky / ambient light, the sun only reaches the first metres;
##     the outside of the portal block keeps the normal sunlit rock material.
##   * every 0.1 s the local player (group "player") is tested against the caves; the result is published in world/maps/MineState.gd
##     (inside_id, depth, dark). world/DayNightCycle.gd reads MineState.dark and fades the sun / moon / ambient light out for the player.
##   * the lamp inside is the helmet lamp of world/maps/MineGear.gd (section 6; it replaced the temporary camera lamp of section 3).
##
## Section 5 (ore veins): every cave gets a child  Veins  (world/maps/MineVeins.gd) with the veins of its kind on the end room's wall.
## الكود مقسم في world/maps/mine/ (سلسلة وراثة)
