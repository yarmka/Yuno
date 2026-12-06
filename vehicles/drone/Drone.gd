extends "res://vehicles/drone/DroneAudioFx.gd"
class_name FpvDrone
## The FPV strike drone in the world (section 3: it flies in and hovers; later sections add the pilot camera, the physics and the crash).
## DroneSystem.gd creates it:  setup(player, start_position, cruise_height)  then add_child().
## Flight: it starts far away and high (out of the player's sight), flies level at cruise height to the point above the player,
## avoids obstacles on the way (rays ahead / sideways / up / down: climbs over or slides around them, never goes through a wall),
## then descends to the hover point above the player and waits. Signal "arrived" is emitted once when it is hovering.

## الكود مقسم في vehicles/drone/ (سلسلة وراثة)
