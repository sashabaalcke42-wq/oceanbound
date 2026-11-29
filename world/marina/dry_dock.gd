extends Node3D
## The public dry dock along the shore from Harbour Town: a jetty with a
## gantry crane beside it, where bigger boats than your own dock can take are
## built, for a fee each visit. Like the personal dock it exposes markers for
## the workshop (`build_site`) and for launching (`berth`), and it emits
## `used` when the player asks to use it; the world opens the workshop.

signal used

const JETTY_LENGTH := 22.0
## The middle of the build site, beside the jetty (x along the shore, -z out
## to sea, from where the jetty meets the land).
const SITE := Vector3(3.7, 0.35, -12.5)
const GANTRY_HALF_SPAN := 2.7
const GANTRY_HEIGHT := 5.6
const STEEL := Color(0.93, 0.72, 0.12)
const DARK := Color(0.2, 0.2, 0.22)

var jetty: Node3D
var build_site: Marker3D
var berth: Marker3D
var use_point: Interactable


func build(shore: Vector3, outward: Vector3, ground: Callable) -> void:
	name = "DryDock"
	jetty = preload("res://world/marina/jetty.gd").new()
	add_child(jetty)
	jetty.call(&"build", &"dry_dock", "Public Dry Dock", shore, outward, JETTY_LENGTH, false, ground)
	# Everything else is laid out in the jetty's own frame.
	global_transform = jetty.global_transform
	jetty.transform = Transform3D.IDENTITY

	build_site = _marker("BuildSite", SITE)
	berth = _marker("Berth", Vector3(SITE.x, 0.6, SITE.z))

	var body := StaticBody3D.new()
	body.name = "GantryBody"
	add_child(body)
	# A gantry crane straddling the build site: two portal frames standing in
	# the water, joined by rails along the top.
	var deck_y := 1.1  # the jetty's deck height
	for dz in [-5.2, 5.2]:
		var z: float = SITE.z + dz
		for sx in [-1.0, 1.0]:
			var x: float = SITE.x + sx * GANTRY_HALF_SPAN
			BuildKit.box(self, body, Vector3(x, (GANTRY_HEIGHT - 4.0) * 0.5, z), Vector3(0.3, GANTRY_HEIGHT + 4.0, 0.3), STEEL)
		BuildKit.box(self, body, Vector3(SITE.x, GANTRY_HEIGHT, z), Vector3(GANTRY_HALF_SPAN * 2.0 + 0.4, 0.4, 0.4), STEEL)
		# Diagonal braces so it reads as a crane, not a goalpost.
		for sx in [-1.0, 1.0]:
			BuildKit.box(self, null, Vector3(SITE.x + sx * (GANTRY_HALF_SPAN - 0.55), GANTRY_HEIGHT - 0.55, z),
					Vector3(0.12, 1.5, 0.12), STEEL).rotation.z = sx * 0.75
	for sx in [-1.0, 1.0]:
		BuildKit.box(self, null, Vector3(SITE.x + sx * GANTRY_HALF_SPAN, GANTRY_HEIGHT + 0.3, SITE.z),
				Vector3(0.25, 0.25, 10.8), STEEL)
	# The hoist: a trolley on the cross beam with slings hanging down.
	BuildKit.box(self, null, Vector3(SITE.x, GANTRY_HEIGHT - 0.35, SITE.z - 5.2), Vector3(0.6, 0.4, 0.6), DARK)
	BuildKit.box(self, null, Vector3(SITE.x, GANTRY_HEIGHT - 1.6, SITE.z - 5.2), Vector3(0.05, 2.2, 0.05), DARK)
	BuildKit.box(self, null, Vector3(SITE.x, GANTRY_HEIGHT - 0.35, SITE.z + 5.2), Vector3(0.6, 0.4, 0.6), DARK)
	BuildKit.box(self, null, Vector3(SITE.x, GANTRY_HEIGHT - 1.6, SITE.z + 5.2), Vector3(0.05, 2.2, 0.05), DARK)
	BuildKit.sign_text(self, "PUBLIC DRY DOCK", Vector3(SITE.x, GANTRY_HEIGHT + 1.3, SITE.z), 150)

	# The yard office's counter on the jetty, facing the build site.
	BuildKit.box(self, jetty.get(&"body"), Vector3(0.75, deck_y + 0.6, -9.0), Vector3(0.6, 1.0, 1.4), Color(0.85, 0.85, 0.82))
	BuildKit.box(self, null, Vector3(0.75, deck_y + 1.12, -9.0), Vector3(0.7, 0.05, 1.5), DARK)
	var fee: int = GameState.FACILITIES[&"dry_dock"]["fee"]
	BuildKit.sign_text(self, "Boats up to 3.25 m x 8.25 m\n$%d a visit" % fee, Vector3(0.75, deck_y + 1.9, -9.0), 40)
	use_point = BuildKit.interaction(self, "UseDryDock", "Use the dry dock ($%d)" % fee,
			Vector3(0.0, deck_y + 1.0, -9.0), Vector3(2.2, 2.2, 2.4))
	use_point.interacted.connect(func(_by): used.emit())


func _marker(marker_name: String, pos: Vector3) -> Marker3D:
	var m := Marker3D.new()
	m.name = marker_name
	m.position = pos
	add_child(m)
	return m
