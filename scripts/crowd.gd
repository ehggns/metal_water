class_name Crowd
extends RefCounted
## Enemy separation: enemies never overlap each other or the squad. Only enemies move.

const CELL_SIZE := 48.0
const MAX_CORRECTION := 4.0
const PASSES := 2


## Pushes overlapping `enemies` apart (PASSES passes on a grid, at most
## MAX_CORRECTION px each), then out of `circle` (x, y = center, z = radius).
static func separate(enemies: Array, circle: Vector3) -> void:
	var bodies: Array[Node2D] = []
	var cells: Array[Vector2i] = []
	var grid := {}
	for child in enemies:
		var body := child as Node2D
		if body.is_queued_for_deletion():
			continue
		var cell := Vector2i((body.position / CELL_SIZE).floor())
		if not grid.has(cell):
			grid[cell] = []
		(grid[cell] as Array).append(bodies.size())
		bodies.append(body)
		cells.append(cell)

	var pairs: Array[Vector2i] = []
	for index in bodies.size():
		var cell := cells[index]
		for y in range(cell.y - 1, cell.y + 2):
			for x in range(cell.x - 1, cell.x + 2):
				for other_index in grid.get(Vector2i(x, y), []):
					if other_index > index:
						pairs.append(Vector2i(index, other_index))

	for _pass in PASSES:
		var corrections := PackedVector2Array()
		corrections.resize(bodies.size())
		for pair in pairs:
			var body := bodies[pair.x]
			var other := bodies[pair.y]
			var offset := other.position - body.position
			var min_distance: float = body.radius + other.radius
			if offset.length_squared() >= min_distance * min_distance:
				continue
			var distance := offset.length()
			var direction := offset / distance if distance > 0.001 else Vector2.from_angle(
				float(posmod(pair.x * 92821 + pair.y * 68917, 360)) * PI / 180.0
			)
			var correction_length := (min_distance - distance) * 0.5
			var correction := direction * correction_length
			corrections[pair.x] -= correction
			corrections[pair.y] += correction
		for index in bodies.size():
			bodies[index].position += corrections[index].limit_length(MAX_CORRECTION)

	var center := Vector2(circle.x, circle.y)
	for index in bodies.size():
		var body := bodies[index]
		var offset := body.position - center
		var min_distance: float = circle.z + body.radius
		if offset.length_squared() < min_distance * min_distance:
			var direction := offset.normalized() if not offset.is_zero_approx() else Vector2.RIGHT
			body.position = center + direction * min_distance
