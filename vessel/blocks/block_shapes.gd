class_name BlockShapes
## Geometry for the shaped hull blocks (wedges, corners, inner corners, and
## their long versions). Each shape is the convex hull of some corners of
## the block's box, so one routine gives its faces (for the model), its
## collision shape, and how much of each cell it fills (for buoyancy).
##
## In a block's own frame, before rotation, the box runs from the origin
## cell's -X -Y -Z corner across `size` cells. Unit coordinates (0..1 across
## the box) pick its corners: y 0 is the bottom, z 1 the back (+Z). Every
## shape keeps its whole bottom; the slopes come down towards the front.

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

static var _faces_cache := {}
static var _fill_cache := {}


## The shape's corner points in the block's own frame, in metres.
static func points(def: BlockDef) -> PackedVector3Array:
	var out := PackedVector3Array()
	var lo := -Vector3.ONE * CELL * 0.5
	var span := Vector3(def.size) * CELL
	for u: Vector3 in _CORNERS.get(def.shape, []):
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
