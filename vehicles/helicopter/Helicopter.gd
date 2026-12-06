extends "res://vehicles/helicopter/HeliDamage.gd"
class_name HelicopterVehicle
## MH-6 helicopter, SECTION 1: engine, take-off and heavy flight. SECTION 2: blades, rotor disc / blur, collision and damage. SECTION 3: free camera, camera-relative steering. SECTION 4: flips, falling and recovery. BOARDING: get in / out with the round button (touch) or F.
##
## * The engine is OFF until the LIFT button is pressed (Space / h_up). Pressing it starts the engine, the blades spin up slowly
##   (SPIN_UP_TIME) and the lift grows with the rotor speed squared, so the take-off is gradual - never a jump.
## * REAL physics: a RigidBody3D chassis (heavy mass + big inertia). The rotor thrust pushes along the body's UP axis, so the helicopter
##   moves only by tilting (momentum + drag, no scripted speed, no speed cap). Drag is smooth, so the speed settles by itself.
## * The body turns slowly and heavily (torque-limited angular acceleration). There is NO tilt / roll limit: it can rotate on every axis.
##   (A weak self-levelling assist only works while it is tilted less than LEVEL_MAX_TILT and the stick is released.)
## * SECTION 2: 4 real blades (procedural, replace the baked rotor mesh) + a rotor disc and fading blur that grow with the rotor speed.
##   The blades are tested every physics step (swept arc + radial ray). A hit does NOT stop them: they pass slightly into the object, the
##   reaction force pushes the helicopter away, the rotor only slows down gradually and the blade base loses integrity (it droops, then
##   breaks off and falls as a real rigid body). BLADES_FAIL_COUNT broken blades = rotor failure: the remaining blades fly off, lift is cut at
##   once and the helicopter is wrecked FOR GOOD (wrecked = true, no repair): HelicopterSystem gives a NEW one when it is called again.
## * SECTION 3: the stick is relative to the ACTIVE CAMERA (get_viewport().get_camera_3d()), not to the body: forward = where the camera looks (flattened
##   to the horizontal plane), back = the opposite, left / right = the camera's left / right. The camera is free (it never follows the body, see
##   HelicopterPreview.gd; in the game the Player camera rig with cfg "free": true). The stick sets a TARGET TILT (attitude control, torque-limited, so
##   the heavy body still needs time and the real thrust / drag physics makes it move); while the stick is held the nose turns slowly to the camera heading.
##   Keys: W/S forward / back, A/D left / right (camera-relative), Q/E turn the nose by hand. Beyond LEVEL_MAX_TILT the old body-rate control is used (section 4).
## * SECTION 4: violent moves are allowed - there is no tilt / roll limit, it can flip on every axis (collisions, blade strikes, the stick beyond LEVEL_MAX_TILT).
##   When the rotor axis points down (tilt > LIFT_CUT_DOT, i.e. upside down) the lift is cut AT ONCE and the rotor-disc air damping goes with it, so it
##   falls under plain gravity. The pilot recovers by hand (no auto-level beyond LEVEL_MAX_TILT, slightly stronger turning while the lift is cut); when the
##   axis is back above LIFT_BACK_DOT the lift returns smoothly (LIFT_RESTORE_RATE). If the rotor is destroyed (section 2) nothing returns: wrecked is permanent.
## * SECTION 5 (sound): recorded start (spin-up) -> live loop -> recorded stop (spin-down), cross-faded by the rotor speed. The loop is a seamless
##   cut of the recording; its pitch / volume follow rotor_power, the collective (climb), forward speed and the sink rate. Extra layers: rotor
##   slap (louder when flying forward, diving or with damaged blades, and towards the side the nose points at) and wind (air speed). A sink-rate
##   warning (the aircraft warning tone) loops for the pilot while he drops fast. Doppler is on for helicopters seen from outside.
## * The other sections build on: rotor_power, engine_on, chassis, set_controls().
##
## API used by the rest of the game:  chassis, piloted, set_piloted(), teleport(), rotor_power, engine_on, speed_kmh(),
## height_above_ground(), altitude(), set_controls(pitch, roll, yaw, lift, descend).
## Keyboard (when piloted):  W/S pitch   Q/E strafe (roll)   A/D turn   Space = LIFT (starts the engine)   C / Ctrl descend.

## الكود مقسم في vehicles/helicopter/ (سلسلة وراثة)
