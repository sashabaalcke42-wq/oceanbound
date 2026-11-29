class_name DevDesigns
## Designs built in code for development and tests. The test tinny is what
## step 2's tutorial will teach the player to build from their starter kit.

## A 3.5 m by 1.75 m aluminium tinny with a 15 hp outboard. Bow is towards -Z.
static func test_tinny() -> VesselDesign:
	var d := VesselDesign.new()
	d.design_name = "Test tinny"
	var hull := &"hull_aluminium"
	var wedge := &"hull_aluminium_wedge"
	# Rotate a wedge so its slope faces down and forward: the raked bow.
	var bow_rot := Orientations.index_of(Basis(Vector3.FORWARD, PI))
	const X0 := -3
	const X1 := 3
	const Z_BOW := -7
	const Z_STERN := 6
	for x in range(X0, X1 + 1):
		d.add_block(wedge, Vector3i(x, 0, Z_BOW), bow_rot)
		for z in range(Z_BOW + 1, Z_STERN + 1):
			d.add_block(hull, Vector3i(x, 0, z))
		# Bow wall and transom.
		d.add_block(hull, Vector3i(x, 1, Z_BOW + 1))
		d.add_block(hull, Vector3i(x, 1, Z_STERN))
	for z in range(Z_BOW + 2, Z_STERN):
		d.add_block(hull, Vector3i(X0, 1, z))
		d.add_block(hull, Vector3i(X1, 1, z))
	# Fittings.
	d.add_block(&"bench_seat", Vector3i(-2, 1, -2))
	d.add_block(&"bench_seat", Vector3i(-1, 1, -2))
	d.add_block(&"bench_seat", Vector3i(0, 1, -2))
	d.add_block(&"bench_seat", Vector3i(1, 1, -2))
	d.add_block(&"bench_seat", Vector3i(2, 1, -2))
	# The driver's seat, at the back beside the motor, within reach of the
	# tiller handle.
	d.add_block(&"bench_seat", Vector3i(-1, 1, 5))
	d.add_block(&"fuel_tank_12l", Vector3i(1, 1, 5))
	# Outboard hangs off the transom, leg down below the hull.
	d.add_block(&"outboard_15hp", Vector3i(0, -2, Z_STERN + 1))
	return d


## A 6.25 m by 2.75 m launch with a wheelhouse and a 90 hp remote outboard:
## the kind of boat the public dry dock is for. Bow is towards -Z.
static func cabin_launch() -> VesselDesign:
	var d := VesselDesign.new()
	d.design_name = "Cabin launch"
	var hull := &"hull_aluminium"
	var bow_rot := Orientations.index_of(Basis(Vector3.FORWARD, PI))
	var side_rot := Orientations.index_of(Basis(Vector3.UP, PI / 2.0))
	const X0 := -5
	const X1 := 5
	const Z_BOW := -12
	const Z_STERN := 12
	for x in range(X0, X1 + 1):
		d.add_block(&"hull_aluminium_wedge", Vector3i(x, 0, Z_BOW), bow_rot)
		for z in range(Z_BOW + 1, Z_STERN + 1):
			d.add_block(hull, Vector3i(x, 0, z))
		for y in [1, 2]:
			d.add_block(hull, Vector3i(x, y, Z_BOW + 1))
			d.add_block(hull, Vector3i(x, y, Z_STERN))
	for z in range(Z_BOW + 2, Z_STERN):
		for y in [1, 2]:
			d.add_block(hull, Vector3i(X0, y, z))
			d.add_block(hull, Vector3i(X1, y, z))
	# The wheelhouse: a windscreen, short side walls with windows, and a roof
	# high enough to stand under. Open at the back.
	const WZ0 := -3
	const WZ1 := 0
	for x in range(-4, 5):
		for y in range(1, 9):
			d.add_block(&"cabin_window" if y >= 5 and y <= 7 and absi(x) <= 3 else &"cabin_panel", Vector3i(x, y, WZ0))
		for z in range(WZ0, WZ1 + 1):
			d.add_block(&"cabin_panel", Vector3i(x, 9, z))
	for sx in [-4, 4]:
		for z in range(WZ0 + 1, WZ1 + 1):
			for y in range(1, 9):
				if y >= 5 and y <= 7 and z < WZ1:
					d.add_block(&"cabin_window", Vector3i(sx, y, z), side_rot)
				else:
					d.add_block(&"cabin_panel", Vector3i(sx, y, z))
	# The helm seat (two cells wide) with the wheel in front of it, under the roof.
	d.add_block(&"seat_helm", Vector3i(-1, 1, -1))
	# Bench seats along the stern for passengers, and the big tank.
	for x in range(-4, 5):
		if absi(x) > 1:
			d.add_block(&"bench_seat", Vector3i(x, 1, 9))
	d.add_block(&"fuel_tank_60l", Vector3i(-1, 1, 6))
	d.add_block(&"outboard_90hp_remote", Vector3i(0, -2, Z_STERN + 1))
	return d
