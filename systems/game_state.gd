extends Node
## The player's progress that is not an item: their boat design, which
## facilities they can build in, and tutorial flags. Saved by SaveGame.

signal player_design_changed

## The design of the player's own boat, or null before they have built one.
var player_design: VesselDesign
var tutorial_done := false
## The dry dock guide has been seen (or skipped).
var dry_dock_tutorial_done := false

## Build limits, in grid cells, for each facility, and what a visit costs.
## The personal dock is yours; the public dry dock in Harbour Town takes boats
## up to about 3.25 m wide and 8.25 m long, for a fee each time you use it.
const FACILITIES := {
	&"personal_dock": {
		"name": "Personal dock",
		"min": Vector3i(-4, -3, -9),
		"max": Vector3i(4, 4, 9),
		"fee": 0,
	},
	&"dry_dock": {
		"name": "Public dry dock",
		"min": Vector3i(-6, -3, -16),
		"max": Vector3i(6, 10, 16),
		"fee": 120,
	},
}


## True if every block of `design` lies inside this facility's build limits.
static func design_fits(design: VesselDesign, facility_id: StringName) -> bool:
	var f: Dictionary = FACILITIES[facility_id]
	var lo: Vector3i = f["min"]
	var hi: Vector3i = f["max"]
	for e in design.blocks:
		for c in VesselDesign.cells_of(e):
			if c.x < lo.x or c.y < lo.y or c.z < lo.z or c.x > hi.x or c.y > hi.y or c.z > hi.z:
				return false
	return true


func set_player_design(d: VesselDesign) -> void:
	player_design = d
	player_design_changed.emit()
