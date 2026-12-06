extends "res://vehicles/car/CarImpactFx.gd"
class_name CarVehicle
## BMW M4 / Toyota GR Supra / Dodge Challenger SRT / Nissan 4x4 pickup (see PROFILES, chosen by car_id) with the Mixamo "Entering Car" / "Exiting Car" animations. Driving: RigidBody3D chassis + own raycast suspension / tyre forces (section 2).
## Car local space (metres): origin on the ground in the middle of the wheelbase, front = +Z, driver side (left) = +X.
##
## Enter: stand in the zone around the car -> the "دخول السيارة" button -> short fade -> the character is placed so that his LEFT
## HAND is exactly on the door handle at the moment the animation grabs it (hand IK keeps it 100% on the handle, fingers closed),
## the door opens by itself, he walks in, sits (hips lowered into the low seat, feet kept on the floor by leg IK), the door closes
## and both hands close on the steering wheel. Exit: the same in reverse (button "خروج").
## Protection: input locked, collision off, no gravity, weapon holstered, fade hides the placement, second tap ignored, the sequence
## aborts safely if the player dies. Not synced to other players yet.
##
## TUNE HERE (car local metres). Set show_markers = true to see the points as coloured balls:
##   red = door handle, green = seat hips, blue = steering wheel.

## الكود مقسم في vehicles/car/ (سلسلة وراثة)
