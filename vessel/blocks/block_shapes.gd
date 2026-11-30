class_name BlockShapes
## Geometry for the shaped hull blocks (wedges, corners, inner corners, and
## their long versions). Each shape is the convex hull of some corners of
## the block's box (or of points on it, for the rounded, V and thin shapes),
## so one routine gives its faces (for the model), its collision shape, and
## how much of each cell it fills (for buoyancy).
##
## In a block's own frame, before rotation, the box runs from the origin
## cell's -X -Y -Z corner across `size` cells. Unit coordinates (0..1 across
## the box) pick its points: y 0 is the bottom, z 1 the back (+Z). The
## slopes come down towards the front; the V shapes come to a keel along
## the bottom middle instead of keeping a flat bottom.

const CELL := VesselDesign.CELL

## Corners of the unit box that each shape keeps.
const _CORNERS := {
	BlockDef.Shape.WEDGE: [
		Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1), Vector3(0, 0, 1),
		Vector3(0, 1, 1), Vector3(1, 1, 1)],
	BlockDef.Shape.CORNER: [
		Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1), Vector3(0, 0, 1),
		Vector3(0, 1, 1)],
	BlockDef.Shape.INNER_CORNER: [
		Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1), Vector3(0, 0, 1),
		Vector3(0, 1, 0), Vector3(0, 1, 1), Vector3(1, 1, 1)],
}

## How thick a plate is, as a share of the cell.
const PLATE := 0.2
## Points along each rounded curve.
const ROUND_STEPS := 6

static var _faces_cache := {}
static var _gap_cache := {}
static var _unit_cache := {}


## The shape's points in unit coordinates.
static func unit_points(shape: BlockDef.Shape) -> Array:
	if _CORNERS.has(shape):
		return _CORNERS[shape]
	if _unit_cache.has(shape):
		return _unit_cache[shape]
	var out: Array = []
	match shape:
		BlockDef.Shape.SLAB:
			out = _box(Vector3.ZERO, Vector3(1, 0.5, 1))
		BlockDef.Shape.PLATE:
			out = _box(Vector3.ZERO, Vector3(1, PLATE, 1))
		BlockDef.Shape.FIN:
			out = _box(Vector3(0.25, 0, 0), Vector3(0.75, 1, 1))
		BlockDef.Shape.V_KEEL:
			out = [Vector3(0.5, 0, 0), Vector3(0.5, 0, 1),
					Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(0, 1, 1), Vector3(1, 1, 1)]
		BlockDef.Shape.V_BOW:
			out = [Vector3(0.5, 0, 1),
					Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(0, 1, 1), Vector3(1, 1, 1)]
		BlockDef.Shape.V_STEM:
			out = [Vector3(0.5, 0, 1), Vector3(0.5, 1, 0), Vector3(0, 1, 1), Vector3(1, 1, 1)]
		BlockDef.Shape.ROUND:
			# A quarter circle about the bottom back edge.
			for x in [0.0, 1.0]:
				out.append(Vector3(x, 0, 1))
				for i in ROUND_STEPS + 1:
					var t := float(i) / ROUND_STEPS * PI * 0.5
					out.append(Vector3(x, sin(t), 1.0 - cos(t)))
		BlockDef.Shape.ROUND_CORNER:
			# Two rounded slopes at right angles, one falling to the front and
			# one to the right: their common part, so it meets both.
			for x in [0.0, 1.0]:
				for z in [0.0, 1.0]:
					out.append(Vector3(x, 0, z))
			for i in ROUND_STEPS + 1:
				for k in ROUND_STEPS + 1:
					var x := float(i) / ROUND_STEPS
					var z := float(k) / ROUND_STEPS
					var y := sqrt(maxf(0.0, minf(1.0 - x * x, 1.0 - (1.0 - z) * (1.0 - z))))
					if y > 1e-4:
						out.append(Vector3(x, y, z))
		BlockDef.Shape.RAKED_PLATE:
			out = [Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, PLATE), Vector3(1, 0, PLATE),
					Vector3(0, 1, 1.0 - PLATE), Vector3(1, 1, 1.0 - PLATE), Vector3(0, 1, 1), Vector3(1, 1, 1)]
	_unit_cache[shape] = out
	return out


static func _box(lo: Vector3, hi: Vector3) -> Array:
	var out: Array = []
	for x in [lo.x, hi.x]:
		for y in [lo.y, hi.y]:
			for z in [lo.z, hi.z]:
				out.append(Vector3(x, y, z))
	return out
static var _fill_cache := {}


## The shape's corner points in the block's own frame, in metres.
static func points(def: BlockDef) -> PackedVector3Array:
	var out := PackedVector3Array()
	var lo := -Vector3.ONE * CELL * 0.5
	var span := Vector3(def.size) * CELL
	for u: Vector3 in unit_points(def.shape):
		var v := u
		if def.mirror:
			v.x = 1.0 - v.x
		out.append(lo + v * span)
	return out


## The shape's faces, each {"normal": Vector3, "d": float, "poly":
## PackedVector3Array} with the polygon wound round its centre, in the
## block's own frame. A point p is inside when normal.dot(p) <= d for all.
static func faces(def: BlockDef) -> Array:
	var key := "%s %s %s %s" % [def.shape, def.size, def.mirror, CELL]
	if _faces_cache.has(key):
		return _faces_cache[key]
	var pts := points(def)
	var centre := Vector3.ZERO
	for p in pts:
		centre += p
	centre /= maxf(pts.size(), 1)
	var out: Array = []
	var eps := 1e-5
	for i in pts.size():
		for j in range(i + 1, pts.size()):
			for k in range(j + 1, pts.size()):
				var n := (pts[j] - pts[i]).cross(pts[k] - pts[i])
				if n.length() < eps:
					continue
				n = n.normalized()
				if n.dot(centre - pts[i]) > 0.0:
					n = -n
				var d := n.dot(pts[i])
				var outside := false
				for p in pts:
					if n.dot(p) > d + eps:
						outside = true
						break
				if outside or out.any(func(f): return f["normal"].is_equal_approx(n)):
					continue
				var poly := PackedVector3Array()
				for p in pts:
					if absf(n.dot(p) - d) < eps:
						poly.append(p)
				out.append({"normal": n, "d": d, "poly": _wind(poly, n)})
	_faces_cache[key] = out
	return out


## Sort a flat polygon's points round its centre.
static func _wind(poly: PackedVector3Array, n: Vector3) -> PackedVector3Array:
	var c := Vector3.ZERO
	for p in poly:
		c += p
	c /= poly.size()
	var u := (poly[0] - c).normalized()
	var v := n.cross(u)
	var arr := Array(poly)
	arr.sort_custom(func(a: Vector3, b: Vector3): return atan2((a - c).dot(v), (a - c).dot(u)) < atan2((b - c).dot(v), (b - c).dot(u)))
	return PackedVector3Array(arr)


## How full each of the block's cells is (0..1), keyed by the cell offset
## from the origin cell in the block's own frame, before rotation.
static func cell_fill(def: BlockDef) -> Dictionary:
	var key := "%s %s %s" % [def.shape, def.size, def.mirror]
	if _fill_cache.has(key):
		return _fill_cache[key]
	var fs := faces(def)
	var out := {}
	if def.size == Vector3i.ONE:
		# One cell: its exact volume, from the faces.
		var vol := 0.0
		for f in fs:
			var poly: PackedVector3Array = f["poly"]
			var area := 0.0
			for i in range(1, poly.size() - 1):
				area += (poly[i] - poly[0]).cross(poly[i + 1] - poly[0]).length() * 0.5
			vol += (f["d"] as float) * area / 3.0
		out[Vector3i.ZERO] = clampf(vol / (CELL * CELL * CELL), 0.0, 1.0)
		_fill_cache[key] = out
		return out
	const N := 8
	for cx in def.size.x:
		for cy in def.size.y:
			for cz in def.size.z:
				var inside := 0.0
				for i in N:
					for j in N:
						for k in N:
							var p := (Vector3(cx, cy, cz) - Vector3.ONE * 0.5 + (Vector3(i, j, k) + Vector3.ONE * 0.5) / N) * CELL
							# A sample right on a slope counts as half in.
							var worst := -INF
							for f in fs:
								worst = maxf(worst, (f["normal"] as Vector3).dot(p) - f["d"])
							if worst < -1e-6:
								inside += 1.0
							elif worst <= 1e-6:
								inside += 0.5
				out[Vector3i(cx, cy, cz)] = inside / (N * N * N)
	_fill_cache[key] = out
	return out


## How far above the bottom of one of a placed block's cells its underside
## sits on average, in metres, with the block turned to `rot`: 0 for a flat
## bottom, about half a cell for a V keel. `cell` is the cell's offset from
## the block's origin in the block's own frame. Floating works from where a
## hull's underside really is, so a V bottom sinks deeper than a flat one.
static func bottom_gap(def: BlockDef, rot: int, cell: Vector3i) -> float:
	var key := "%s %d %s" % [def.id, rot, cell]
	if _gap_cache.has(key):
		return _gap_cache[key]
	var fs := faces(def)
	var b := Orientations.basis(rot)
	var inv := b.inverse()
	var centre := b * (Vector3(cell) * CELL)
	const N := 6
	const H := 16
	var total := 0.0
	var count := 0
	for i in N:
		for k in N:
			for j in H:
				var p := centre + Vector3((i + 0.5) / N - 0.5, (j + 0.5) / H - 0.5, (k + 0.5) / N - 0.5) * CELL
				var local := inv * p
				var inside := true
				for f in fs:
					if (f["normal"] as Vector3).dot(local) > (f["d"] as float) + 1e-6:
						inside = false
						break
				if inside:
					total += float(j) / H * CELL
					count += 1
					break
	var gap := total / count if count > 0 else 0.0
	_gap_cache[key] = gap
	return gap
