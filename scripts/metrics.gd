class_name MetricsLogger
extends RefCounted
## Records the proxy rows of a human run and writes them as CSV (the evaluation columns).

var _rows: Array[Dictionary] = []


## Adds one row (Arena.proxy_snapshot) and clears the per-interval counters.
func sample(arena: Arena) -> void:
	_rows.append(arena.proxy_snapshot())
	arena.player.clear_tick_events()
	arena.spawner.jackpots_tick = 0


func row_count() -> int:
	return _rows.size()


func clear() -> void:
	_rows.clear()


## Writes all rows to `path` and creates its folder. False when there are no rows or on a file error.
func write_csv(path: String) -> bool:
	if _rows.is_empty():
		return false
	_ensure_dir(path)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error(
			"MetricsLogger: cannot open %s: %s"
			% [path, error_string(FileAccess.get_open_error())]
		)
		return false
	var fields: Array = _rows[0].keys()
	file.store_csv_line(PackedStringArray(fields))
	for row in _rows:
		var values := PackedStringArray()
		for field in fields:
			values.append(str(row[field]))
		file.store_csv_line(values)
	return true


func _ensure_dir(path: String) -> void:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
