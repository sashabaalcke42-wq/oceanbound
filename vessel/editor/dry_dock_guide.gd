class_name DryDockGuide
## The short guide shown the first time the player uses the public dry dock.
## Unlike the first-boat tutorial there is no blueprint to copy: some steps
## move on when the player has done something, the rest with a Next button.
## Each step has a title, a hint, and either "done" (a Callable taking the
## DesignEditor) or nothing, for a step read and moved on from by hand.

static func steps() -> Array[Dictionary]:
	var dd: Dictionary = GameState.FACILITIES[&"dry_dock"]
	var size_m: Vector3 = Vector3(dd["max"] - dd["min"] + Vector3i.ONE) * VesselBuilder.CELL
	var fee: int = dd["fee"]
	return [
		{
			"title": "Welcome to the dry dock",
			"hint": "There is room here for a boat up to %.2f m wide and %.2f m long, and tall enough for a wheelhouse. The grid shows the space. The $%d fee covers this whole visit, however long you build." % [size_m.x, size_m.z, fee],
		},
		{
			"title": "Make her bigger",
			"hint": "Add hull blocks until the boat is longer or wider than your own dock can take (%.2f m by %.2f m). New hull blocks are sold at Marine Supplies in town." % _personal_dock_size(),
			"done": func(ed: DesignEditor) -> bool: return not ed.design.blocks.is_empty() and not GameState.design_fits(ed.design, &"personal_dock"),
		},
		{
			"title": "Power and fuel",
			"hint": "A bigger, heavier hull needs more push. Marine Supplies sells 40 hp and 90 hp remote outboards and a 60 L tank. Remote motors are steered from a helm seat with a wheel. The panel on the right shows the top speed, draft and balance as you build.",
		},
		{
			"title": "Cabins and windows",
			"hint": "Cabin panels and windows are light but do not float the boat, so stand them on the hull. Turn windows with R so the glass faces the way you look out. Keep heavy things low and check that the balance line still says level.",
		},
		{
			"title": "Launch from here",
			"hint": "When the panel says Ready to launch, press Launch and she goes in beside this jetty. A boat too big for your own dock can only be rebuilt here, but you can moor it anywhere.",
			"done": func(ed: DesignEditor) -> bool: return (VesselBuilder.analyse(ed.design)["problems"] as Array).is_empty() and not GameState.design_fits(ed.design, &"personal_dock"),
		},
	]


static func _personal_dock_size() -> Array:
	var pd: Dictionary = GameState.FACILITIES[&"personal_dock"]
	var s := Vector3(pd["max"] - pd["min"] + Vector3i.ONE) * VesselBuilder.CELL
	return [s.x, s.z]
