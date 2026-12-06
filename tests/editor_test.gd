extends Node3D
## Headless checks for the workshop: editing rules, inventory accounting,
## undo, the tutorial blueprint, and the workshop scene itself.
## Run: godot --headless --path . res://tests/editor_test.tscn

var _failures: Array[String] = []


func _ready() -> void:
	Inventory.clear()
	StarterKit.give_kit()
	var kit := StarterKit.kit_counts()
	var f: Dictionary = GameState.FACILITIES[&"personal_dock"]
	var ed := DesignEditor.new(VesselDesign.new(), f["min"], f["max"])

	# Placement rules.
	_check(ed.place(&"hull_aluminium", Vector3i(0, 0, 0), 0) == "", "places a hull block")
	_check(ed.place(&"hull_aluminium", Vector3i(0, 0, 0), 0) != "", "refuses to overlap")
	_check(ed.place(&"hull_aluminium", Vector3i(40, 0, 0), 0) != "", "refuses outside the facility")
	_check(Inventory.count(&"hull_aluminium") == kit[&"hull_aluminium"] - 1, "placing uses a block from the inventory")
	ed.undo()
	_check(ed.design.blocks.is_empty() and Inventory.count(&"hull_aluminium") == kit[&"hull_aluminium"], "undo returns the block")
	ed.redo()
	_check(ed.design.blocks.size() == 1, "redo puts it back")
	ed.clear_all()
	_check(ed.design.blocks.is_empty() and Inventory.count(&"hull_aluminium") == kit[&"hull_aluminium"], "clear returns everything")

	# A dragged rectangle is one undo step.
	var rect: Array[Vector3i] = []
	for x in 3:
		for z in 4:
			rect.append(Vector3i(x, 0, z))
	_check(ed.place_many(&"hull_aluminium", rect, 0) == 12, "a 3 by 4 drag places 12 blocks")
	ed.undo()
	_check(ed.design.blocks.is_empty(), "one undo removes the whole drag")

	# The outboard hangs from the cell you click.
	var o := DesignEditor.origin_for_target(&"outboard_15hp", Vector3i(0, 1, 7), 0)
	_check(o == Vector3i(0, -2, 7), "outboard anchors by its top cell (%s)" % o)

	# Build the blueprint the way the tutorial does, step by step.
	var bp := StarterKit.blueprint()
	var steps := StarterKit.tutorial_steps()
	for s in steps:
		for e in bp.blocks:
			if (s["covers"] as Callable).call(e) and not ed.matches_blueprint_entry(e):
				var target: Vector3i = e["cell"] + Orientations.rotate_cell(e["rot"], BlockLibrary.get_block(e["id"]).anchor)
				var problem := ed.place(e["id"], DesignEditor.origin_for_target(e["id"], target, e["rot"]), e["rot"])
				if problem != "":
					_check(false, "blueprint block %s at %s: %s" % [e["id"], e["cell"], problem])
		var p := ed.blueprint_progress(bp, s["covers"])
		_check(p.x == p.y and p.y > 0, "tutorial step \"%s\" complete (%d / %d)" % [s["title"], p.x, p.y])
	for id in StarterKit.SPARES:
		_check(Inventory.count(id) == StarterKit.SPARES[id], "only the spare %s are left over" % id)
	var a := VesselBuilder.analyse(ed.design)
	_check((a["problems"] as Array).is_empty(), "finished tinny has no problems %s" % [a["problems"]])
	_check((a["warnings"] as Array).is_empty(), "finished tinny has no warnings %s" % [a["warnings"]])
	var est: Dictionary = a["estimates"]
	print("Estimates: draft %.1f cm, freeboard %.0f cm, top speed %.1f kn" % [
		est["draft"] * 100.0, est["freeboard"] * 100.0, est["top_speed_kn"]])
	_check(est["top_speed_kn"] > 13.0 and est["top_speed_kn"] < 20.0, "estimated top speed is close to the simulated 16 kn")

	# Problems the workshop should catch.
	var floating := VesselDesign.new()
	floating.add_block(&"hull_aluminium", Vector3i(0, 0, 0))
	floating.add_block(&"hull_aluminium", Vector3i(3, 0, 0))
	var fa := VesselBuilder.analyse(floating)
	_check((fa["problems"] as Array).any(func(t): return "not attached" in t), "detects loose blocks")
	_check((fa["problems"] as Array).any(func(t): return "helm" in t), "requires a helm seat")
	var high := StarterKit.blueprint()
	for e in high.blocks:
		if e["id"] == &"outboard_15hp":
			e["cell"] = Vector3i(0, 1, 7)
	_check((VesselBuilder.analyse(high)["warnings"] as Array).any(func(t): return "propeller" in t), "warns when the propeller is out of the water")

	# Outboards: one tiller motor with the driver in reach, or remote motors
	# steered from a helm seat with a wheel, never both.
	var has := func(design: VesselDesign, word: String) -> bool:
		return (VesselBuilder.analyse(design)["problems"] as Array).any(func(t): return word in t)
	var bp_stats := VesselBuilder.compute_stats(StarterKit.blueprint())
	var grip: Vector3 = bp_stats["engines"][0]["grip"]
	var seat: Vector3 = bp_stats["helm_position"]
	_check(bp_stats["has_helm"] and Vector2(seat.x - grip.x, seat.z - grip.z).length() < VesselBuilder.TILLER_REACH,
			"the starter boat's driver sits within reach of the tiller")
	var two_tillers := StarterKit.blueprint()
	two_tillers.add_block(&"outboard_15hp", Vector3i(-2, -2, 7))
	_check(has.call(two_tillers, "only one tiller"), "only one tiller outboard per boat")
	var mixed := StarterKit.blueprint()
	mixed.add_block(&"outboard_15hp_remote", Vector3i(-2, -2, 7))
	_check(has.call(mixed, "mixed"), "tiller and remote outboards can't be mixed")
	var far := StarterKit.blueprint()
	for e in far.blocks:
		if e["id"] == &"bench_seat" and e["cell"] == Vector3i(-1, 1, 5):
			e["cell"] = Vector3i(-1, 1, 0)
	_check(has.call(far, "within reach"), "the driver's seat must be within reach of the tiller")
	var remote := StarterKit.blueprint()
	for e in remote.blocks:
		if e["id"] == &"outboard_15hp":
			e["id"] = &"outboard_15hp_remote"
	_check(has.call(remote, "wheel"), "remote outboards need a helm seat with a wheel")
	remote.add_block(&"seat_helm", Vector3i(-1, 1, 3))
	remote.add_block(&"outboard_15hp_remote", Vector3i(-2, -2, 7))
	var ra := VesselBuilder.analyse(remote)
	_check((ra["problems"] as Array).is_empty(), "twin remote outboards with a wheel are fine %s" % [ra["problems"]])
	_check(is_equal_approx(ra["stats"]["total_thrust"], 4800.0), "both remote outboards push")
	_check((ra["stats"]["wheel_grips"] as Array).size() == 2, "the wheel gives both hands a place")

	# Loading needs the blocks.
	var big := VesselDesign.new()
	for x in 9:
		for z in 19:
			big.add_block(&"hull_aluminium", Vector3i(x - 4, 0, z - 9))
	var before := ed.design.blocks.size()
	_check(ed.load_design(big) != "" and ed.design.blocks.size() == before, "loading a design you lack blocks for is refused")

	# The public dry dock takes bigger boats than the personal dock.
	var launch := DevDesigns.cabin_launch()
	_check(GameState.design_fits(launch, &"dry_dock"), "the cabin launch fits the dry dock")
	_check(not GameState.design_fits(launch, &"personal_dock"), "the cabin launch is too big for your own dock")
	_check(GameState.design_fits(StarterKit.blueprint(), &"personal_dock"), "the starter tinny fits your own dock")
	var la := VesselBuilder.analyse(launch)
	_check((la["problems"] as Array).is_empty(), "the cabin launch has no problems %s" % [la["problems"]])
	_check((la["warnings"] as Array).is_empty(), "the cabin launch has no warnings %s" % [la["warnings"]])
	# Two big outboards on a short hull with nothing up front to balance them.
	var stern_heavy := StarterKit.blueprint()
	for e in stern_heavy.blocks.duplicate():
		if e["id"] == &"outboard_15hp":
			var cell: Vector3i = e["cell"]
			stern_heavy.blocks.erase(e)
			stern_heavy.add_block(&"outboard_90hp_remote", cell, e.get("rot", 0))
	var sh := VesselBuilder.analyse(stern_heavy)
	print("stern-heavy tinny: %.2f of its length behind the middle, %.0f kg" % [sh["estimates"]["tail_heavy"], sh["stats"]["mass"]])
	_check((sh["warnings"] as Array).any(func(t): return "heavy at the back" in t), "a 90 hp on the tinny warns it's heavy at the back")
	_check(la["stats"]["fuel_capacity"] >= 60.0, "the big tank holds 60 L")
	_check(la["estimates"]["top_speed_kn"] > 15.0, "the 90 hp launch is quick (%.0f kn)" % la["estimates"]["top_speed_kn"])
	var dd: Dictionary = GameState.FACILITIES[&"dry_dock"]
	Inventory.add(&"hull_aluminium")
	var big_ed := DesignEditor.new(VesselDesign.new(), dd["min"], dd["max"])
	_check(big_ed.place(&"hull_aluminium", Vector3i(5, 0, 14), 0) == "", "the dry dock lets you build out to 3 m wide and 8 m long")
	_check(ed.placement_problem(&"hull_aluminium", Vector3i(5, 0, 14), 0) != "", "your own dock does not")
	big_ed.clear_all()
	var market: Resource = load("res://data/shops/marine_supplies.tres")
	for id in [&"outboard_40hp_remote", &"outboard_90hp_remote", &"fuel_tank_60l", &"cabin_panel", &"cabin_window"]:
		_check(BlockLibrary.get_block(id) != null, "%s is a block" % id)
		_check(str(market.get(&"stock")).contains(String(id)), "the marine shop sells %s" % id)
	# Bigger motors draw their air higher up, under a bigger cowling.
	var e15: Dictionary = VesselBuilder.compute_stats(remote)["engines"][0]
	var e90: Dictionary = la["stats"]["engines"][0]
	_check((e90["intake"] as Vector3).y - (e90["head"] as Vector3).y > (e15["intake"] as Vector3).y - (e15["head"] as Vector3).y,
			"the 90 hp's air intake sits higher on its bigger cowling")

	# The second parts pack: fishing gear, the anchor, lighter hulls and a 25 hp.
	var gear := StarterKit.blueprint()
	gear.add_block(&"rod_holder", Vector3i(-3, 2, 4))
	gear.add_block(&"rod_holder", Vector3i(3, 2, 4))
	gear.add_block(&"bait_tank", Vector3i(-2, 1, 0))
	gear.add_block(&"anchor_winch", Vector3i(0, 1, -5))
	gear.add_block(&"bilge_pump_large", Vector3i(2, 1, 0))
	var gs: Dictionary = VesselBuilder.compute_stats(gear)
	_check(gs["rod_holders"] == 2 and gs["bait_tank"] and gs["anchor_rode"] == 40.0, "fishing gear and the anchor show up in the boat's stats")
	_check(is_equal_approx(gs["pump_lps"], VesselBuilder.compute_stats(StarterKit.blueprint())["pump_lps"] + 6000.0 / 3600.0), "the big bilge pump adds to the small one")
	var ga := VesselBuilder.analyse(gear)
	_check((ga["problems"] as Array).is_empty() and (ga["warnings"] as Array).is_empty(), "a tinny with the gear is fine %s %s" % [ga["problems"], ga["warnings"]])
	var glass := StarterKit.blueprint()
	for e in glass.blocks:
		if e["id"] == &"hull_aluminium":
			e["id"] = &"hull_fibreglass"
		elif e["id"] == &"hull_aluminium_wedge":
			e["id"] = &"hull_fibreglass_wedge"
	var alu_a := VesselBuilder.analyse(StarterKit.blueprint())
	var glass_a := VesselBuilder.analyse(glass)
	_check(glass_a["stats"]["mass"] < alu_a["stats"]["mass"] and glass_a["estimates"]["top_speed_kn"] >= alu_a["estimates"]["top_speed_kn"],
			"a fibreglass tinny is lighter and no slower")
	var t25 := StarterKit.blueprint()
	for e in t25.blocks:
		if e["id"] == &"outboard_15hp":
			e["id"] = &"outboard_25hp"
	var a25 := VesselBuilder.analyse(t25)
	_check((a25["problems"] as Array).is_empty() and (a25["warnings"] as Array).is_empty(), "the 25 hp fits the starter tinny %s %s" % [a25["problems"], a25["warnings"]])
	_check(a25["estimates"]["top_speed_kn"] > alu_a["estimates"]["top_speed_kn"], "and makes it faster")
	for id in [&"outboard_25hp", &"hull_fibreglass", &"hull_fibreglass_wedge", &"anchor_winch", &"rod_holder", &"bait_tank", &"bilge_pump_large", &"railing"]:
		_check(BlockLibrary.get_block(id) != null and str(market.get(&"stock")).contains(String(id)), "%s is a block the marine shop sells" % id)
		var one := VesselDesign.new()
		one.add_block(id, Vector3i.ZERO)
		_check(VesselBuilder.mesh_for(one).get_surface_count() > 0, "%s has a model" % id)

	# Hull shapes: how much of their cells they fill, and their faces.
	var fill_of := func(id: StringName) -> Dictionary: return BlockShapes.cell_fill(BlockLibrary.get_block(id))
	var near := func(a: float, b: float) -> bool: return absf(a - b) < 0.04
	_check(near.call(fill_of.call(&"hull_aluminium_wedge")[Vector3i.ZERO], 0.5), "a wedge fills half its cell")
	_check(near.call(fill_of.call(&"hull_aluminium_corner")[Vector3i.ZERO], 1.0 / 3.0), "a corner fills a third")
	_check(near.call(fill_of.call(&"hull_aluminium_inner_corner")[Vector3i.ZERO], 5.0 / 6.0), "an inner corner fills five sixths")
	var lw: Dictionary = fill_of.call(&"hull_aluminium_long_wedge")
	_check(near.call(lw[Vector3i(0, 0, 0)], 0.25) and near.call(lw[Vector3i(0, 0, 1)], 0.75), "a long slope fills a quarter of its front cell and three quarters of the back")
	var lc: Dictionary = fill_of.call(&"hull_aluminium_long_corner_l")
	_check(near.call(lc[Vector3i(0, 0, 0)] + lc[Vector3i(0, 0, 1)], 2.0 / 3.0), "a long corner fills two thirds of a cell in all")
	var face_count := func(id: StringName) -> int: return BlockShapes.faces(BlockLibrary.get_block(id)).size()
	_check(face_count.call(&"hull_aluminium_wedge") == 5 and face_count.call(&"hull_aluminium_corner") == 5
			and face_count.call(&"hull_aluminium_inner_corner") == 7, "shapes have the right faces (wedge 5, corner 5, inner corner 7)")
	var pl: PackedVector3Array = BlockShapes.points(BlockLibrary.get_block(&"hull_aluminium_long_corner_l"))
	var pr: PackedVector3Array = BlockShapes.points(BlockLibrary.get_block(&"hull_aluminium_long_corner_r"))
	_check(pl[4].x < 0.0 and pr[4].x > 0.0, "left and right long corners are mirror images")
	for id in [&"corner", &"inner_corner", &"long_wedge", &"long_corner_l", &"long_corner_r"]:
		for mat in ["aluminium", "fibreglass"]:
			var bid := StringName("hull_%s_%s" % [mat, id])
			_check(BlockLibrary.get_block(bid) != null and str(market.get(&"stock")).contains(String(bid)), "%s is sold" % bid)
	# The conventional hull pieces: each sold, modelled, and floating by its
	# real volume.
	var fills := {&"half": 0.5, &"plate": BlockShapes.PLATE, &"v_keel": 0.5, &"v_bow": 1.0 / 3.0,
			&"v_stem": 1.0 / 6.0, &"round": PI / 4.0, &"round_corner": 2.0 / 3.0, &"keel_strip": 0.5,
			&"steep_wedge": 1.0, &"extra_long_wedge": 1.5, &"long_inner_corner_l": 5.0 / 3.0,
			&"long_inner_corner_r": 5.0 / 3.0, &"long_v_bow": 2.0 / 3.0}
	for suffix in fills:
		for mat in ["aluminium", "fibreglass"]:
			var bid := StringName("hull_%s_%s" % [mat, suffix])
			var def := BlockLibrary.get_block(bid)
			_check(def != null and str(market.get(&"stock")).contains(String(bid)), "%s is sold" % bid)
			if def == null:
				continue
			var one := VesselDesign.new()
			one.add_block(bid, Vector3i.ZERO)
			_check(VesselBuilder.mesh_for(one).get_surface_count() > 0, "%s has a model" % bid)
			if mat == "aluminium":
				var total := 0.0
				var fl: Dictionary = fill_of.call(bid)
				for k in fl:
					total += fl[k]
				_check(absf(total - fills[suffix]) < 0.05, "%s fills %.2f of a cell (%.2f)" % [suffix, total, fills[suffix]])
	for id in [&"cabin_roof", &"cabin_angled_panel", &"cabin_raked_panel", &"windscreen"]:
		_check(BlockLibrary.get_block(id) != null and str(market.get(&"stock")).contains(String(id)), "%s is sold" % id)
	var keel := BlockLibrary.get_block(&"hull_aluminium_v_keel")
	_check(absf(BlockShapes.bottom_gap(keel, 0, Vector3i.ZERO) / BlockShapes.CELL - 0.5) < 0.1, "a V keel's underside sits half a cell up on average")
	_check(BlockShapes.bottom_gap(BlockLibrary.get_block(&"hull_aluminium_wedge"), 0, Vector3i.ZERO) < 0.001, "a wedge sitting on its flat bottom has no gap")
	var runabout := VesselBuilder.analyse(DevDesigns.v_hull_runabout())
	_check((runabout["problems"] as Array).is_empty() and (runabout["warnings"] as Array).is_empty(),
			"a V-hull runabout built from them is ready to launch %s %s" % [runabout["problems"], runabout["warnings"]])
	_check(GameState.design_fits(DevDesigns.v_hull_runabout(), &"personal_dock"), "and it fits your own dock")

	# A bow of corners and slopes still floats and builds.
	var shaped := StarterKit.blueprint()
	var shaped_stats := VesselBuilder.compute_stats(shaped)
	for e in shaped.blocks:
		if e["id"] == &"hull_aluminium_wedge" and (e["cell"].x == -3 or e["cell"].x == 3):
			e["id"] = &"hull_aluminium_corner"
	var sa := VesselBuilder.analyse(shaped)
	_check((sa["problems"] as Array).is_empty(), "a bow with corner blocks is fine %s" % [sa["problems"]])
	_check(sa["stats"]["displacement_kg"] < shaped_stats["displacement_kg"], "corners float a little less than wedges")
	var sb := VesselBuilder.build(shaped, [] as Array[String])
	_check(sb != null and sb.get_children().any(func(c): return c is CollisionShape3D and c.shape is ConvexPolygonShape3D), "shaped blocks collide as their real shape")
	if sb:
		sb.free()

	# Grid raycast: straight down onto a block hits its top face.
	var occ := {Vector3i(1, 0, 2): 0}
	var hit := GridRaycast.cast(Vector3(1.2, 6.0, 2.1), Vector3.DOWN, occ)
	_check(hit["hit"] and hit["cell"] == Vector3i(1, 0, 2) and hit["normal"] == Vector3i(0, 1, 0), "raycast finds the top face")

	# The workshop scene opens with the tutorial and tracks progress.
	Inventory.clear()
	StarterKit.give_kit()
	var ws: Node3D = preload("res://vessel/editor/workshop.gd").new()
	add_child(ws)
	ws.call(&"open", VesselDesign.new(), f, true)
	var text: String = ws.call(&"tutorial_text")
	_check(text.begins_with("Step 1 of 5"), "workshop starts the tutorial at step 1")
	var wed: DesignEditor = ws.get(&"editor")
	var bottom: Array[Vector3i] = []
	for e in StarterKit.blueprint().blocks:
		if e["id"] == &"hull_aluminium" and e["cell"].y == 0:
			bottom.append(e["cell"])
	wed.place_many(&"hull_aluminium", bottom, 0)
	_check((ws.call(&"tutorial_text") as String).begins_with("Step 2 of 5"), "laying the bottom moves the tutorial to step 2")
	var outline: MeshInstance3D = ws.get(&"_outline")
	_check(outline.mesh != null and outline.mesh.get_surface_count() > 0, "step 2 shows an outline of the bow blocks")
	_check(ws.get(&"selected_block") == &"hull_aluminium_wedge", "step 2 selects the angled hull block")
	_check(ws.call(&"current_rot") == StarterKit.blueprint().blocks.filter(
			func(e): return e["id"] == &"hull_aluminium_wedge")[0]["rot"], "step 2 pre-rotates the block to match")

	ws.queue_free()

	# The dry dock's guide: read-only steps move on with Next, building ones by themselves.
	GameState.dry_dock_tutorial_done = false
	var dws: Node3D = preload("res://vessel/editor/workshop.gd").new()
	add_child(dws)
	dws.call(&"open", VesselDesign.new(), GameState.FACILITIES[&"dry_dock"], false, DryDockGuide.steps(), &"dry_dock_tutorial_done")
	_check((dws.call(&"tutorial_text") as String).begins_with("Step 1 of 5: Welcome"), "the dry dock guide starts with a welcome")
	_check(dws.call(&"tutorial_wants_next"), "the welcome step has a Next button")
	dws.call(&"next_tutorial_step")
	_check((dws.call(&"tutorial_text") as String).contains("Make her bigger"), "Next moves on to building bigger")
	_check(not dws.call(&"tutorial_wants_next"), "the building step waits for you to build")
	var dwed: DesignEditor = dws.get(&"editor")
	var long_row: Array[Vector3i] = []
	for z in range(-12, 13):
		long_row.append(Vector3i(0, 0, z))
	for i in long_row.size():
		Inventory.add(&"hull_aluminium")
	dwed.place_many(&"hull_aluminium", long_row, 0)
	_check((dws.call(&"tutorial_text") as String).contains("Power and fuel"), "a hull too long for your own dock moves the guide on")
	dws.call(&"next_tutorial_step")
	dws.call(&"next_tutorial_step")
	_check((dws.call(&"tutorial_text") as String).contains("Launch from here"), "the guide ends on launching")
	var dui: Control = dws.get(&"_ui")
	var buttons: Dictionary = dui.get(&"_block_buttons")
	_check(Inventory.count(&"outboard_90hp_remote") == 0 and not (buttons[&"outboard_90hp_remote"] as Button).visible,
			"parts you don't own are left off the block list")
	_check((buttons[&"hull_aluminium"] as Button).visible, "parts you own are listed")
	Inventory.add(&"railing")
	_check((buttons[&"railing"] as Button).visible, "a part shows up as soon as you buy it")
	Inventory.remove(&"railing")
	dws.call(&"skip_tutorial")
	_check(GameState.dry_dock_tutorial_done and dws.call(&"tutorial_text") == "", "skipping the guide remembers it")
	dws.queue_free()

	print("%d failure(s)" % _failures.size())
	get_tree().quit(1 if not _failures.is_empty() else 0)


func _check(ok: bool, what: String) -> void:
	print(("  PASS  " if ok else "  FAIL  ") + what)
	if not ok:
		_failures.append(what)
