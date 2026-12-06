extends RefCounted
## State of the FPS team-deathmatch map (world/maps/FpsTdmMap.gd sets it while the real map is in the tree).
## While active:
##   * the phone cannot be opened (ui/PhoneSystem.gd)
##   * no car / helicopter / drone can be requested (CarSystem / HelicopterSystem / DroneSystem)
##   * the RPG cannot be selected (ui/WeaponDB.gd, weapons/WeaponController.gd)
##   * every other weapon has unlimited ammo (weapons/WeaponController.gd)

static var active: bool = false
