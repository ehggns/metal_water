class_name WorldView
extends RefCounted
## Presentation only: the endless floor and the props around the leader, from a
## hash of (cell, seed), so one seed always shows the same world.

const FLOOR_TEXTURE := preload("res://assets/environment/floor_mixed.png")
const FLOOR_MODULATE := Color(0.65, 0.72, 0.84)
const PROP_TEXTURES: Array[Texture2D] = [
	preload("res://assets/environment/crate.png"),
	preload("res://assets/environment/sandbag_barrier.png"),
	preload("res://assets/environment/jungle_edge.png"),
	preload("res://assets/environment/fuel_barrel.png"),
	preload("res://assets/environment/concrete_rubble.png"),
	preload("res://assets/environment/checkpoint_barricade.png"),
]
const CHUNK_SIZE := 256.0
const DRAW_SIZE := Vector2(1280.0, 960.0)
const PROP_CELL_SIZE := 128.0


## The floor chunk that contains `position`.
static func chunk_of(position: Vector2) -> Vector2i:
	return Vector2i(floori(position.x / CHUNK_SIZE), floori(position.y / CHUNK_SIZE))


## Draws the floor and the props around `chunk` on `canvas`.
static func draw(canvas: CanvasItem, chunk: Vector2i, world_seed: int) -> void:
	var world_rect := Rect2(Vector2(chunk) * CHUNK_SIZE - DRAW_SIZE * 0.5, DRAW_SIZE)
	canvas.draw_texture_rect(FLOOR_TEXTURE, world_rect, true, FLOOR_MODULATE)
	for prop in props_in(world_rect, world_seed):
		var texture := PROP_TEXTURES[prop[0]]
		canvas.draw_texture(texture, prop[1] - texture.get_size() * 0.5)


## [texture index, position] of each prop in `rect`; none near the start.
static func props_in(rect: Rect2, world_seed: int) -> Array:
	var props := []
	var first := Vector2i(
		floori(rect.position.x / PROP_CELL_SIZE),
		floori(rect.position.y / PROP_CELL_SIZE),
	)
	var last := Vector2i(
		ceili(rect.end.x / PROP_CELL_SIZE),
		ceili(rect.end.y / PROP_CELL_SIZE),
	)
	for y in range(first.y, last.y):
		for x in range(first.x, last.x):
			var cell := Vector3i(x, y, world_seed)
			var roll := posmod(hash(cell), 100)
			if roll >= 22:
				continue
			var position_ := Vector2(x, y) * PROP_CELL_SIZE + Vector2(
				64 + posmod(hash(cell + Vector3i(0, 0, 1)), 49) - 24,
				64 + posmod(hash(cell + Vector3i(0, 0, 2)), 49) - 24,
			)
			if position_.length() >= 120.0:
				props.append([roll % PROP_TEXTURES.size(), position_])
	return props
