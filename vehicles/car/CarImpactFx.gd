extends "res://vehicles/car/CarNet.gd"


func _crash_sparks(strength: float) -> void:
	if strength < SPARK_MIN_STRENGTH:
		return
	if chassis == null or not is_inside_tree():
		return
	var pos: Vector3 = chassis.global_position + chassis.global_transform.basis.y * 0.5
	var nrm: Vector3 = Vector3.UP
	var st: PhysicsDirectBodyState3D = PhysicsServer3D.body_get_direct_state(chassis.get_rid())
	var best: float = -1.0
	if st != null:
		for i in st.get_contact_count():
			if st.get_contact_local_normal(i).y >= 0.35:
				continue
			var imp: float = st.get_contact_impulse(i).length()
			if imp > best:
				best = imp
				pos = st.get_contact_collider_position(i)
				nrm = st.get_contact_local_normal(i)
	if best < 0.0:
		var hv := Vector3(chassis.linear_velocity.x, 0.0, chassis.linear_velocity.z)
		if hv.length() > 0.5:
			pos += hv.normalized() * real_length * 0.5
			nrm = -hv.normalized()
	CollisionSparks.burst(get_tree().current_scene, pos, nrm, strength)


## True only when the body touches something SIDEWAYS (wall, car, kerb face): contacts whose normal points up are just the road under the car.
func _side_contact() -> bool:
	if chassis.get_contact_count() <= 0:
		return false
	var st: PhysicsDirectBodyState3D = PhysicsServer3D.body_get_direct_state(chassis.get_rid())
	if st == null:
		return false
	var need := p_mass * 0.35 * st.step   # impulse of a real push (resting / sliver contacts are far below it)
	for i in st.get_contact_count():
		if st.get_contact_local_normal(i).y >= 0.35:
			continue   # ground / slopes: not a wall
		if st.get_contact_impulse(i).length() > need:
			return true
	return false
