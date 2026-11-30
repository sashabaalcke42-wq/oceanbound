extends RigidBody3D
## A live boat in the world. Built by VesselBuilder from a VesselDesign.
##
## Physics model:
## - Buoyancy: each hull column pushes up in proportion to how much of it is
##   under the wave surface, at its own position, so boats pitch and roll on
##   waves and a lopsided design lists. People and water aboard add weight
##   where they are, so the boat trims and heels with its load.
## - Drag: light along the hull, heavy sideways, so boats carve turns rather
##   than slide. It acts on the boat's speed through the water, and the water
##   itself moves with the waves, so boats surge and get set back by swell.
##   Above about twice hull speed the hull starts planing and drag drops.
## - Wind pushes on the hull above the water and turns a drifting boat.
## - Thrust: each engine pushes at its propeller. Thrust falls off as the
##   boat approaches the propeller's pitch speed, and fades as the propeller
##   lifts towards the surface (ventilation), when the engine races.
##   Outboards steer by swinging their thrust.
## - Water aboard: waves higher than the gunwale slop in, collect in the
##   bottom of the boat, slosh to the low side and weigh it down. A bilge
##   pump or bailing gets it out. An engine whose powerhead goes under dies.
## - Mooring: left alongside a jetty, a boat is held by its lines.
## Tuning numbers live in `profile` so they can be adjusted without code.

signal engine_state_changed(running: bool)
signal fuel_empty

const GRAVITY := 9.81
const AIR_DENSITY := 1.2
const IDLE_RPM := 900.0
const MAX_RPM := 5800.0

## Drag coefficients are per square metre of waterplane; rotational damping
## values are decay rates per second.
const DEFAULT_PROFILE := {
	"drag_forward": 3.0,
	"drag_lateral": 70.0,
	"drag_lateral_linear": 160.0,
	"planing_drag_factor": 0.55,
	"heave_damping": 900.0,
	"yaw_damping": 1.6,
	"yaw_damping_per_ms": 0.55,
	"pitch_damping": 1.2,
	## Pitching is damped harder the faster the hull runs, as it does for a
	## real planing hull: the water rushing under the bottom resists the bow
	## rising or falling. A boat with its engine's weight at the stern would
	## otherwise rear up off every wave it meets at speed.
	"pitch_damping_per_ms": 0.3,
	## Rolling is damped harder: the flat bottom and chines of a real hull
	## resist it strongly, so a boat landing off a wave askew settles back.
	"roll_damping": 2.6,
	"reverse_thrust_factor": 0.4,
	"thrust_height_assist": 0.75,
	"throttle_rate": 1.1,
	"steer_rate": 3.0,
	## Air drag on the part above the water (Cd times area fraction).
	"windage": 0.9,
	## Most lift the water can give, in boat weights (see the buoyancy loop).
	"max_lift_ratio": 2.0,
	## How fast (m/s) a rising wave face can carry the hull up with it. Any
	## faster and a boat at speed is launched off every crest.
	"max_wave_lift_rate": 2.0,
	## Share of the water's roll and pitch damping that still acts in the air.
	"air_rotation_damping": 0.35,
	## How readily water pours in over a submerged gunwale.
	"ingress_rate": 1.7,
	## Mooring lines: spring (per kg of boat) and damping, and slack in metres.
	"mooring_spring": 0.6,
	"mooring_damping": 1.4,
	"mooring_slack": 0.4,
}

var profile: Dictionary = DEFAULT_PROFILE.duplicate()

var design: VesselDesign
var stats: Dictionary

## Throttle lever, -1 (full astern) to 1 (full ahead).
var throttle := 0.0
## Current steering, -1 (port) to 1 (starboard).
var steer := 0.0
var engine_running := false
var fuel_l := 0.0
## Engine revs, for the instruments and the engine sound.
var rpm := 0.0
## Litres of water slopping about in the bottom of the boat.
var water_l := 0.0
## Where the boat is tied up, if it is.
var moored := false
## Held by the anchor (see toggle_anchor) rather than by lines to a jetty.
var anchored := false
var _board_area: Interactable
var _right_area: Interactable
var mooring_transform := Transform3D()

## Set every frame by whoever is at the helm (player or AI pilot).
var input_throttle_axis := 0.0
var input_steer_axis := 0.0
var input_throttle_zero := false

## Read-only telemetry for the HUD, effects and tests.
var speed_ms := 0.0
var submerged_ratio := 0.0
## How much of the propeller's grip is left (0 = spinning in air).
var prop_grip := 1.0

var _payloads := {}  # key -> [mass, local position]
## The water height under each buoyancy column last tick.
var _prev_surface := PackedFloat32Array()
## Sideways middle of the hull's waterplane (local x). Thrust is shifted by
## how far the centre of mass sits off it (see `_apply_thrust`).
var _hull_center_x := 0.0
var _helm_occupant: Node3D
var _water_shift := Vector3.ZERO
var _water_payload := [0.0, Vector3.ZERO]
## How much water has got into the engine, 0 to 1. It climbs while the
## powerhead is under water (fast when running, since the engine sucks it
## in), costs power and makes it misfire, and at 1 the engine stalls,
## hydrolocked. Above water it slowly clears; a locked engine has to be
## cranked by hand (R at the helm) to pump the water out of the cylinders.
var engine_flood := 0.0
var hydrolocked := false
var _head_wet := false
## How long the engines' air intakes have been under, without a break.
var _wet_time := 0.0
var _misfire := 0.0
var _flood_rng := RandomNumberGenerator.new()
const FLOOD_RATE_RUNNING := 0.4   # per second under water, engine running
const FLOOD_RATE_OFF := 0.08      # per second under water, engine off
const CLEAR_RATE_RUNNING := 0.08  # per second above water, running it dry
const CLEAR_RATE_OFF := 0.02
const CRANK_CLEARS := 0.15        # each pull of the starter on a locked engine
const UNLOCK_BELOW := 0.45


func setup(p_design: VesselDesign, p_stats: Dictionary) -> void:
	design = p_design
	stats = p_stats
	fuel_l = stats["fuel_capacity"]
	var area_sum := 0.0
	for col: Dictionary in stats["columns"]:
		_hull_center_x += (col["pos"] as Vector3).x * (col["area"] as float)
		area_sum += col["area"]
	_hull_center_x = _hull_center_x / area_sum if area_sum > 0.0 else 0.0
	_apply_mass_properties()
	# We do our own water drag, so turn the default damping off.
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.05
	can_sleep = false
	continuous_cd = false
	_add_helm_seat()
	_add_righting()
	var fx := preload("res://vessel/vessel_effects.gd").new()
	fx.name = "Effects"
	add_child(fx)


func _process(_delta: float) -> void:
	# Swing each outboard to where its thrust points.
	var engines: Array = stats.get("engines", [])
	for i in engines.size():
		var pivot := get_node_or_null(NodePath("Outboard%d" % i)) as Node3D
		if pivot:
			pivot.basis = Basis(Vector3.UP, steer * (engines[i]["steer"] as float))


## Where the driver's hand goes on a tiller outboard, in world space, or null
## if the boat is not steered by tiller.
func tiller_grip() -> Variant:
	for child in get_children():
		if child.name.begins_with("Outboard"):
			var m := child.get_child(0).get_node_or_null(^"TillerGrip") as Node3D
			if m:
				return m.global_position
	return null


func has_helm() -> bool:
	return stats.get("has_helm", false)


## Seat position for a helm occupant, in world space.
func helm_transform() -> Transform3D:
	return global_transform * Transform3D(Basis(), stats["helm_position"])


func set_engine_running(on: bool) -> void:
	if on and stats["engines"].is_empty():
		EventBus.notify.emit("This boat has no engine.")
		return
	if on and fuel_l <= 0.0:
		EventBus.notify.emit("Out of fuel.")
		return
	if on and not engine_running and _head_wet:
		EventBus.notify.emit("The engine is under water. Bail the boat out first.")
		return
	if on and not engine_running and hydrolocked:
		_crank_clear()
		return
	if on == engine_running:
		return
	# A wet engine may not catch first time.
	if on and engine_flood > 0.15 and _flood_rng.randf() < engine_flood:
		EventBus.notify.emit("It turns over, coughs and won't catch. Engine %d%% flooded, try again." % roundi(engine_flood * 100.0))
		return
	engine_running = on
	if not on:
		throttle = 0.0
	engine_state_changed.emit(on)


## A pull on a hydrolocked engine: water squirts out of the plug holes.
func _crank_clear() -> void:
	engine_flood = maxf(engine_flood - CRANK_CLEARS, 0.0)
	if engine_flood < UNLOCK_BELOW:
		hydrolocked = false
		EventBus.notify.emit("Water sprays out and the engine turns over freely. Engine %d%% flooded. Press R to start." % roundi(engine_flood * 100.0))
	else:
		EventBus.notify.emit("You crank it over and water spurts out. Engine %d%% flooded, keep cranking (R)." % roundi(engine_flood * 100.0))


## How much of its power the engine makes, with water in it and the odd
## misfire.
func engine_power() -> float:
	if not engine_running:
		return 0.0
	return (1.0 - 0.65 * engine_flood) * (0.15 if _misfire > 0.0 else 1.0)


## Extra weight on board, such as the player or cargo.
func set_payload(key: StringName, mass_kg: float, local_pos: Vector3) -> void:
	_payloads[key] = [mass_kg, local_pos]
	_apply_mass_properties()


func clear_payload(key: StringName) -> void:
	if _payloads.erase(key):
		_apply_mass_properties()


func set_helm_occupant(who: Node3D) -> void:
	_helm_occupant = who
	if who:
		# Lines to a jetty are let go when you take the helm; the anchor
		# stays down until you raise it or put the throttle on.
		if not anchored:
			moored = false
		set_payload(&"helm", 80.0, stats["helm_position"] + Vector3.UP * 0.6)
	else:
		clear_payload(&"helm")
		input_throttle_axis = 0.0
		input_steer_axis = 0.0
		input_throttle_zero = false
		try_moor()


func helm_occupant() -> Node3D:
	return _helm_occupant


## Drop or raise the anchor, if the boat has an anchor winch. Returns what
## happened, for the player.
func toggle_anchor() -> String:
	if anchored:
		anchored = false
		moored = false
		return "Anchor up. You're drifting."
	if stats.get("anchor_rode", 0.0) <= 0.0:
		return "This boat has no anchor. Marine Supplies sells an anchor winch."
	if moored:
		return "You're already tied up."
	if linear_velocity.length() > 1.5:
		return "Slow down before dropping the anchor."
	var depth := sea_depth()
	if depth > stats["anchor_rode"]:
		return "Too deep to anchor here (%d m). The chain reaches %d m." % [roundi(depth), roundi(stats["anchor_rode"])]
	moor_here()
	anchored = true
	return "Anchor down in %d m of water. Q raises it, or just put the throttle on." % roundi(depth)


## How deep the sea is under the boat.
func sea_depth() -> float:
	var island := get_tree().get_first_node_in_group(&"island")
	var ground: float = island.call(&"height_at", global_position.x, global_position.z) if island else -30.0
	return maxf(Waves.height_at(global_position.x, global_position.z) - ground, 0.0)


## Tie up if we are stopped beside a jetty or dock. Returns true if moored.
func try_moor() -> bool:
	if anchored:
		return false  # it stays on its anchor until that is raised
	if engine_running and absf(throttle) > 0.05:
		return false
	if linear_velocity.length() > 1.5:
		return false
	var point := nearest_landing(6.0)
	if point == null:
		return false
	moor_alongside(point.get_parent() as Node3D)
	return true


## The nearest place to step ashore (a jetty or dock's disembark point)
## within `within` metres, or null.
func nearest_landing(within: float) -> Node3D:
	var best: Node3D = null
	var best_d := within
	for n: Node3D in get_tree().get_nodes_in_group(&"disembark_points"):
		var d := Vector2(n.global_position.x - global_position.x, n.global_position.z - global_position.z).length()
		if d < best_d:
			best_d = d
			best = n
	return best


## Put lines out to a jetty: the boat is drawn in parallel to it, a little
## off its side, on whichever side it already lies, facing whichever way along
## it is nearer to its current heading.
func moor_alongside(jetty: Node3D) -> void:
	if jetty == null:
		moor_here()
		return
	var inv := jetty.global_transform.affine_inverse()
	var local := inv * global_position
	var side := signf(local.x) if absf(local.x) > 0.01 else 1.0
	var deck_half := 1.2  # jetties and docks are 2.4 m wide
	var jetty_len: float = jetty.get(&"length") if jetty.get(&"length") != null else 18.0
	var target := Vector3(side * (deck_half + stats["beam"] * 0.5 + 0.6), 0.0,
			clampf(local.z, -jetty_len + 2.0, -3.0))
	var along := jetty.global_basis.z
	along.y = 0.0
	along = along.normalized()
	var fwd := -global_basis.z
	if fwd.dot(along) < 0.0:
		along = -along
	# The boat's forward (-Z) lies along `along`.
	var yaw := atan2(-along.x, -along.z)
	var origin := jetty.global_transform * target
	origin.y = global_position.y
	moored = true
	anchored = false
	mooring_transform = Transform3D(Basis(Vector3.UP, yaw), origin)


func moor_here() -> void:
	moored = true
	mooring_transform = global_transform


## Take some litres of water out (a bucket, a pump).
func bail(litres: float) -> void:
	water_l = maxf(water_l - litres, 0.0)


## How full of water the boat is, 0 to 1.
func water_fraction() -> float:
	var cap: float = stats.get("bilge_capacity_l", 0.0)
	return water_l / cap if cap > 0.0 else 0.0


func _physics_process(delta: float) -> void:
	_update_controls(delta)
	if _board_area:
		# Only offered to someone who is not already aboard.
		var p := get_tree().get_first_node_in_group(&"player")
		_board_area.enabled = _helm_occupant == null and p != null and p.call(&"current_boat") != self
	if _right_area:
		_right_area.enabled = is_capsized()
	var xf := global_transform
	var com_world := xf * center_of_mass
	var area: float = maxf(stats["waterplane_area"], 0.05)
	var total_buoyancy := 0.0

	# Buoyancy and heave damping, per hull column. An open boat counts the air
	# inside it as buoyant, so a boat shoved under (by a wave, a jetty or a
	# bump on the shore) would get many times its weight in lift and be
	# fired out of the water like a cork, often landing upside down. Real
	# boats swamp instead, so the lift is capped at a few times the weight;
	# the water coming in over the side does the rest.
	var pushes: Array = []
	var columns: Array = stats["columns"]
	if _prev_surface.size() != columns.size():
		_prev_surface.resize(columns.size())
		_prev_surface.fill(NAN)
	for ci in columns.size():
		var col: Dictionary = columns[ci]
		var p: Vector3 = xf * (col["pos"] as Vector3)
		var hh: float = col["half_height"]
		var surface := Waves.height_at(p.x, p.z)
		# How fast the water rises or falls under this part of the hull, as
		# the boat moves over the waves. Heave damping works against the hull
		# moving through the water, not against moving at all, so a hull
		# driving into a rising wave face is lifted with it instead of
		# ploughing in.
		var surface_rate := 0.0 if is_nan(_prev_surface[ci]) else (surface - _prev_surface[ci]) / delta
		_prev_surface[ci] = surface
		var frac := clampf((surface - (p.y - hh)) / (hh * 2.0), 0.0, 1.0)
		if frac <= 0.0:
			continue
		var lift := Waves.GRAVITY * VesselBuilder.WATER_DENSITY * (col["volume"] as float) * frac
		total_buoyancy += lift
		# Push at the centre of the submerged part of the column.
		var at := Vector3(p.x, p.y - hh + hh * frac, p.z)
		var v_point := linear_velocity + angular_velocity.cross(at - com_world)
		var damping: float = -profile["heave_damping"] * (col["area"] as float) * frac * (v_point.y - clampf(surface_rate, -profile["max_wave_lift_rate"], profile["max_wave_lift_rate"]))
		# Never more than the column's own buoyancy, so a steep wave lifts the
		# hull but cannot throw it into the air.
		damping = clampf(damping, -lift, lift)
		pushes.append([lift, damping, at])
	# The cap covers the heave damping as well as the lift: a hull slamming
	# into a wave face at speed would otherwise get both, several times its
	# weight, and be thrown into the air nose first.
	var cap: float = profile["max_lift_ratio"] * mass * GRAVITY
	var lift_scale := minf(1.0, cap / maxf(total_buoyancy, 0.001))
	var total_up := 0.0
	for push: Array in pushes:
		push[0] = (push[0] as float) * lift_scale + (push[1] as float)
		total_up += maxf(push[0], 0.0)
	var up_scale := minf(1.0, cap / maxf(total_up, 0.001))
	for push: Array in pushes:
		var up: float = push[0]
		if up > 0.0:
			up *= up_scale
		apply_force(Vector3.UP * up, (push[2] as Vector3) - global_position)

	submerged_ratio = total_buoyancy / (mass * GRAVITY)
	var wet := clampf(submerged_ratio, 0.0, 1.0)

	# Hull drag in the boat's own frame (-Z is forward), against the water's
	# own movement under the waves.
	var water_vel := Waves.water_velocity(global_position.x, global_position.z)
	var v_local := xf.basis.inverse() * (linear_velocity - water_vel)
	speed_ms = -(xf.basis.inverse() * linear_velocity).z
	# Displacement hull speed, roughly 0.4 * sqrt(g * length).
	var hull_speed := 0.4 * sqrt(Waves.GRAVITY * maxf(stats["length"], 1.0))
	var planing := smoothstep(hull_speed * 2.0, hull_speed * 3.2, absf(v_local.z))
	var k_fwd: float = profile["drag_forward"] * area * lerpf(1.0, profile["planing_drag_factor"], planing)
	var k_lat: float = profile["drag_lateral"] * area
	var c_lat: float = profile["drag_lateral_linear"] * area
	var drag := Vector3(
		-(k_lat * absf(v_local.x) + c_lat) * v_local.x,
		0.0,
		-(k_fwd * absf(v_local.z) + c_lat * 0.05) * v_local.z)
	apply_central_force(xf.basis * drag * wet)

	# Rotational damping from the water, as a decay rate (per second) scaled
	# by the boat's own inertia so it behaves the same for any size of boat.
	var w_local := xf.basis.inverse() * angular_velocity
	var damp := Vector3(
		-(profile["pitch_damping"] + profile["pitch_damping_per_ms"] * absf(v_local.z)) * inertia.x * w_local.x,
		-(profile["yaw_damping"] + profile["yaw_damping_per_ms"] * absf(v_local.z)) * inertia.y * w_local.y,
		-profile["roll_damping"] * inertia.z * w_local.z)
	# A little even in the air, so a boat that leaves a wave does not keep
	# tumbling: it lands roughly the way it took off.
	apply_torque(xf.basis * damp * maxf(wet, profile["air_rotation_damping"]))

	_apply_wind(xf)
	_update_flood(_powerhead_under(xf), delta)
	_apply_thrust(xf, delta)
	_update_water(xf, delta)
	_apply_mooring(delta)


func _update_controls(delta: float) -> void:
	if input_throttle_zero:
		throttle = 0.0
	else:
		throttle = clampf(throttle + input_throttle_axis * profile["throttle_rate"] * delta, -1.0, 1.0)
		# A small detent at neutral so it is easy to stop.
		if input_throttle_axis == 0.0 and absf(throttle) < 0.04:
			throttle = 0.0
	steer = move_toward(steer, input_steer_axis, profile["steer_rate"] * delta)
	if not engine_running:
		throttle = 0.0
	if engine_running and absf(throttle) > 0.05:
		if anchored:
			anchored = false
			EventBus.notify.emit("You haul the anchor up and get under way.")
		moored = false
	# Revs follow the throttle with a little lag, and race when the propeller
	# loses its grip on the water.
	var target := 0.0
	if engine_running:
		target = lerpf(IDLE_RPM, MAX_RPM, absf(throttle)) * lerpf(1.25, 1.0, prop_grip)
		# Water in the engine drags the revs down, and a misfire stumbles them.
		target *= lerpf(1.0, 0.7, engine_flood) * (0.55 if _misfire > 0.0 else 1.0)
	rpm = lerpf(rpm, minf(target, MAX_RPM * 1.15), 1.0 - exp(-(3.0 if target > rpm else 1.5) * delta))


func _apply_wind(xf: Transform3D) -> void:
	# Area above the water, side-on and end-on: the boat's length or beam times
	# its freeboard. Pushes at the middle of that area.
	var rel := Waves.wind - linear_velocity
	rel.y = 0.0
	if rel.length_squared() < 0.01:
		return
	var freeboard := maxf(0.15, (1.0 - submerged_ratio) * 0.6)
	var local := xf.basis.inverse() * rel
	var side_area: float = stats["length"] * freeboard
	var end_area: float = stats["beam"] * freeboard
	var area := absf(local.x) / rel.length() * side_area + absf(local.z) / rel.length() * end_area
	var force: Vector3 = rel * rel.length() * 0.5 * AIR_DENSITY * profile["windage"] * area
	# Windage sits a little forward of the middle on most hulls, so a drifting
	# boat swings its bow downwind.
	var at := xf * (center_of_mass + Vector3(0, 0.3, -stats["length"] * 0.12)) - global_position
	apply_force(force, at)


func _apply_thrust(xf: Transform3D, delta: float) -> void:
	if not engine_running:
		prop_grip = 1.0
		return
	var grip_sum := 0.0
	for e: Dictionary in stats["engines"]:
		var burn: float = e["burn"] * maxf(absf(throttle), 0.1) * delta / 3600.0
		fuel_l = maxf(fuel_l - burn, 0.0)
		var prop: Vector3 = xf * (e["pos"] as Vector3)
		# Full grip 25 cm under the surface, none at the surface.
		var depth := Waves.height_at(prop.x, prop.z) - prop.y
		var grip := clampf((depth + 0.02) / 0.27, 0.0, 1.0)
		# With the bow far up (off a wave, or landing stern first) the
		# propeller sucks down air and the push, nearly straight up by then,
		# would only stand the boat on its tail.
		grip *= 1.0 - smoothstep(0.35, 0.7, absf((xf.basis * Vector3.FORWARD).y))
		grip_sum += grip
		var dir: Vector3 = Basis(Vector3.UP, steer * (e["steer"] as float)) * (e["forward"] as Vector3)
		var power: float = throttle if throttle >= 0.0 else throttle * profile["reverse_thrust_factor"]
		power *= engine_power()
		# A propeller pushes less the faster the water comes at it.
		var inflow := (xf.basis.inverse() * linear_velocity).dot(e["forward"] as Vector3) * signf(power)
		var pitch: float = e.get("pitch_speed", 14.0)
		var load := clampf(1.0 - maxf(inflow, 0.0) / pitch, 0.0, 1.0)
		# Push from the propeller's position along the boat, but at a height
		# partway up towards the centre of mass. Real hulls get planing lift
		# that resists the bow-up moment of a low thrust line; this stands in
		# for it without a full hydrodynamic model.
		var local_at: Vector3 = e["pos"]
		local_at.y = lerpf(local_at.y, center_of_mass.y, profile["thrust_height_assist"])
		# Sideways, push in line with the centre of mass, as the hull's grip on
		# the water does for a real boat. Otherwise a driver sitting to one side
		# of a centreline motor would slew the boat round every time it sped up.
		# (Twin motors keep their spacing, so they can still steer by thrust.)
		local_at.x += center_of_mass.x - _hull_center_x
		var push: Vector3 = dir * (e["thrust"] as float) * power * grip * load
		# The steering part of the push swings the stern round; applied low on
		# the leg it would also heel a fast boat hard over in every turn, so
		# it acts at the height of the centre of mass.
		var along: Vector3 = (e["forward"] as Vector3) * push.dot(e["forward"] as Vector3)
		var side_at := local_at
		side_at.y = center_of_mass.y
		apply_force(xf.basis * along, xf * local_at - global_position)
		apply_force(xf.basis * (push - along), xf * side_at - global_position)
	prop_grip = grip_sum / maxf(stats["engines"].size(), 1)
	if fuel_l <= 0.0:
		set_engine_running(false)
		fuel_empty.emit()
		EventBus.notify.emit("The engine coughs and dies. Out of fuel.")


## How deep the deepest engine air intake (under the top of its cowling) is
## under the water, in metres; 0 if they are all dry.
func _powerhead_under(xf: Transform3D) -> float:
	var deepest := 0.0
	for e: Dictionary in stats["engines"]:
		var intake: Vector3 = xf * (e.get("intake", e.get("head", e["pos"])) as Vector3)
		deepest = maxf(deepest, Waves.height_at(intake.x, intake.z) - intake.y)
	return deepest


func _update_flood(depth: float, delta: float) -> void:
	var wet := depth > 0.0
	_head_wet = wet
	_misfire = maxf(_misfire - delta, 0.0)
	if stats["engines"].is_empty():
		return
	var before := engine_flood
	_wet_time = _wet_time + delta if wet else 0.0
	if wet:
		# A splash over the cowling lets in a little; a dunk lets in a lot.
		# The cowling sheds a quick dip (the stern dropping off a wave): it
		# is staying under that floods an engine.
		var soak := clampf(depth / 0.15, 0.2, 1.0) * lerpf(0.15, 1.0, smoothstep(0.0, 1.0, _wet_time))
		engine_flood = minf(engine_flood + (FLOOD_RATE_RUNNING if engine_running else FLOOD_RATE_OFF) * soak * delta, 1.0)
	elif not hydrolocked:
		engine_flood = maxf(engine_flood - (CLEAR_RATE_RUNNING if engine_running else CLEAR_RATE_OFF) * delta, 0.0)
	if engine_running:
		# A wet engine misfires, more often the wetter it is.
		if engine_flood > 0.2 and _misfire <= 0.0 and _flood_rng.randf() < engine_flood * 2.5 * delta:
			_misfire = _flood_rng.randf_range(0.12, 0.35)
		if engine_flood >= 1.0:
			hydrolocked = true
			set_engine_running(false)
			EventBus.notify.emit("The engine chokes on water and seizes: hydrolocked. Get it above water, then crank it clear with R.")
		elif before < 0.5 and engine_flood >= 0.5:
			EventBus.notify.emit("The engine is sputtering, it's taking on water!")


## Water over the gunwale comes in; the pump takes it out; it gathers in the
## bottom of the boat on whichever side is low.
func _update_water(xf: Transform3D, delta: float) -> void:
	var cap: float = stats.get("bilge_capacity_l", 0.0)
	if cap <= 0.0:
		return
	var inflow := 0.0
	for o: Dictionary in stats["openings"]:
		var p: Vector3 = xf * (o["pos"] as Vector3)
		var over := Waves.height_at(p.x, p.z) - p.y
		if over > 0.0:
			# Flow over a weir: width times head to the power 1.5.
			inflow += profile["ingress_rate"] * sqrt(o["area"] as float) * pow(over, 1.5) * 1000.0
	water_l = clampf(water_l + inflow * delta - (stats.get("pump_lps", 0.0) as float) * delta, 0.0, cap)

	# The water's centre of mass slides towards the low side, with a little lag
	# so it sloshes.
	var down := xf.basis.inverse() * Vector3.DOWN
	var ext: Vector3 = stats["bilge_extent"]
	var fill := clampf(water_l / cap, 0.0, 1.0)
	var target := Vector3(
		clampf(down.x * 4.0, -1.0, 1.0) * ext.x,
		-ext.y + ext.y * fill,
		clampf(down.z * 4.0, -1.0, 1.0) * ext.z) * (1.0 - fill * 0.7)
	_water_shift = _water_shift.lerp(target, 1.0 - exp(-2.5 * delta))
	var kg := water_l
	var pos: Vector3 = (stats["bilge_center"] as Vector3) + _water_shift
	if absf(kg - _water_payload[0]) > 0.5 or pos.distance_to(_water_payload[1]) > 0.03:
		_water_payload = [kg, pos]
		if kg > 0.2:
			set_payload(&"water", kg, pos)
		else:
			clear_payload(&"water")


func _apply_mooring(_delta: float) -> void:
	if not moored:
		return
	var off := mooring_transform.origin - global_position
	off.y = 0.0
	var slack: float = profile["mooring_slack"]
	var stretch := minf(maxf(off.length() - slack, 0.0), 1.2)
	var v := linear_velocity
	v.y = 0.0
	var f: Vector3 = off.normalized() * stretch * mass * profile["mooring_spring"] * 10.0 - v * mass * profile["mooring_damping"] * 0.5
	apply_central_force(f)
	# Hold the heading too.
	var want := mooring_transform.basis.get_euler().y
	var yaw_err := angle_difference(global_rotation.y, want)
	apply_torque(Vector3.UP * (yaw_err * 4.0 - angular_velocity.y * 3.0) * inertia.y)


func _apply_mass_properties() -> void:
	var m: float = stats["mass"]
	var moment: Vector3 = stats["center_of_mass"] * m
	var points: Array = stats["point_masses"].duplicate()
	for key in _payloads:
		var pm: Array = _payloads[key]
		m += pm[0]
		moment += pm[1] * pm[0]
		points.append(pm)
	var com := moment / m
	var inertia := Vector3.ZERO
	for pm in points:
		var r: Vector3 = (pm[1] as Vector3) - com
		var pmass: float = pm[0]
		inertia += pmass * Vector3(r.y * r.y + r.z * r.z, r.x * r.x + r.z * r.z, r.x * r.x + r.y * r.y)
	mass = m
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = com
	self.inertia = inertia.max(Vector3.ONE * 0.5)


## The helm seat: walk up to it on deck and press E to take the helm.
func _add_helm_seat() -> void:
	if not has_helm():
		return
	var area := Interactable.new()
	area.name = "BoardArea"
	area.prompt = "Take the tiller" if stats.get("tiller_count", 0) > 0 else "Take the helm"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.4, 1.8, 1.4)
	shape.shape = box
	area.add_child(shape)
	area.position = stats["helm_position"] + Vector3.UP * 0.6
	add_child(area)
	area.interacted.connect(_on_helm_requested)
	# From a dock or jetty beside the boat, one press takes you aboard and
	# straight to the helm.
	var centre := Vector3.ZERO
	for col: Dictionary in stats["columns"]:
		centre += col["pos"]
	centre /= maxf(stats["columns"].size(), 1)
	_board_area = Interactable.new()
	_board_area.name = "BoardFromShore"
	_board_area.prompt = "Step aboard and take the helm"
	var bshape := CollisionShape3D.new()
	var bbox := BoxShape3D.new()
	bbox.size = Vector3(stats["beam"] + 1.5, 3.0, stats["length"] + 1.0)
	bshape.shape = bbox
	_board_area.add_child(bshape)
	_board_area.position = Vector3(centre.x, (stats["helm_position"] as Vector3).y + 0.6, centre.z)
	add_child(_board_area)
	_board_area.interacted.connect(_on_helm_requested)


## Swimming beside an upturned boat, E rolls it back over. It comes up
## swamped, so there is bailing to do.
func _add_righting() -> void:
	_right_area = Interactable.new()
	_right_area.name = "RightBoat"
	_right_area.prompt = "Roll the boat back upright"
	_right_area.enabled = false
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var reach := maxf(stats["length"], stats["beam"]) + 2.5
	box.size = Vector3(reach, 3.0, reach)
	shape.shape = box
	_right_area.add_child(shape)
	add_child(_right_area)
	_right_area.interacted.connect(func(_by): right_up())


func is_capsized() -> bool:
	return global_basis.y.y < 0.2


func right_up() -> void:
	var at := global_position
	at.y = Waves.height_at(at.x, at.z) + VesselBuilder.float_height(stats)
	global_transform = Transform3D(Basis(Vector3.UP, global_rotation.y), at)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	water_l = maxf(water_l, stats["bilge_capacity_l"] * 0.4)
	EventBus.notify.emit("You heave the boat back over. It's half full of water: bail it out (B) before you go.")


func _on_helm_requested(by: Node) -> void:
	if _helm_occupant:
		return
	if by.has_method(&"take_helm"):
		by.call(&"take_helm", self)
