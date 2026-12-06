extends "res://ui/touch/TouchState.gd"
class_name TouchControls
## Mobile HUD laid out from the reference screenshot (1600x720). All positions are in that reference space
## and scaled to the screen; left things hug the left edge, right things the right edge, the top buttons the centre.
## Working: joystick (move), run (hold = sprint after a short delay, double-tap = jump), crouch (toggle),
## video (camera toggle), health strip under the minimap. The top row is one "more" button that
## unfolds hammer (build) / chat / mic / like / video to the left. The chat button opens ui/ChatSystem.gd and the phone button opens ui/PhoneSystem.gd (they listen to button_pressed). Placeholders: mic, like.
## The top-left button (id "exit", drawn as a pause icon) opens the pause menu: PauseMenu.gd listens to button_pressed("exit").
## Death / respawn is drawn by ui/DeathScreen.gd (this HUD only stops reacting to touches while the player is dead).
## The minimap + health strip are real nodes in ui/Minimap.tscn.

## الكود مقسم في ui/touch/ (سلسلة وراثة)
