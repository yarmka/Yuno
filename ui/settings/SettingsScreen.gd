extends "res://ui/settings/SettingsPages.gd"
class_name SettingsScreen
## Full-screen settings (a separate screen, not a panel on the pause menu).
## Tabs: Graphics (with a LIVE PREVIEW of the real world), Audio, Controls, Game.
## Every slider / toggle writes to GameSettings and is applied immediately; nothing is a placeholder.
## Also owns the always-on overlays that depend on settings: FPS counter, vignette, dynamic resolution.

## الكود مقسم في ui/settings/ (سلسلة وراثة)
