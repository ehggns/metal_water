extends Node2D
## The human play session around one Arena: camera, extraction timer, run log,
## restart and an optional trained director (`--director=safe_pressure|near_miss`).
## The screen is the Hud.

const SAMPLE_INTERVAL := 0.5

@export var run_duration := Arena.RUN_DURATION

@onready var arena: Arena = $Arena
@onready var camera: Camera2D = $Camera2D
@onready var hud: Hud = $CanvasLayer

var _logger := MetricsLogger.new()
var _sample_accum := 0.0
var _run_id := ""
var _saved := false
var _save_ok := false
var director_name := "baseline"
var _director: MLPPolicy = null


func _ready() -> void:
	_load_director()
	hud.arena = arena
	hud.director_name = director_name
	_start_run()


func _load_director() -> void:
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--director="):
			continue
		var requested := arg.get_slice("=", 1)
		var path := "res://data/models/director_%s_policy.json" % requested
		if requested not in ["safe_pressure", "near_miss"] or not FileAccess.file_exists(path):
			push_error("Game: no trained director '%s' at %s; using the baseline" % [requested, path])
			return
		_director = MLPPolicy.load_json(path)
		director_name = requested


func _start_run() -> void:
	_run_id = str(int(Time.get_unix_time_from_system()))
	_logger.clear()
	_sample_accum = 0.0
	_saved = false
	_save_ok = false


func _process(delta: float) -> void:
	camera.position = arena.player.position
	hud.refresh_upgrade_menu()
	if hud.upgrade_panel.visible:
		_update_hud()
		return
	if arena.alive and arena.run_time >= run_duration:
		arena.finish_victory()
	if arena.alive:
		_sample_accum += delta
		if _sample_accum >= SAMPLE_INTERVAL:
			_sample_accum -= SAMPLE_INTERVAL
			var observation := DirectorAgent.observe(arena)
			_logger.sample(arena)
			if _director != null:
				DirectorAgent.apply(arena.spawner, _director.forward(observation))
	elif not _saved:
		_save_run()
		_saved = true

	_update_hud()
	hud.update_sos_pointers()
	if not arena.alive and Input.is_action_just_pressed("restart"):
		arena.reset_episode()
		_start_run()


func _update_hud() -> void:
	hud.run_duration = run_duration
	hud.save_note = (
		"Run saved (%d samples)." % _logger.row_count()
		if _save_ok
		else "RUN SAVE FAILED: see console."
	)
	hud.refresh()


func _save_run() -> void:
	var base := "res://data/runs" if OS.has_feature("editor") else "user://runs"
	var directory := "%s/human-%s-%s" % [base, director_name, _run_id]
	_save_ok = _logger.write_csv("%s/metrics.csv" % directory)
	_write_self_report_template("%s/self_report.json" % directory)


func _write_self_report_template(path: String) -> void:
	var directory := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory):
		DirAccess.make_dir_recursive_absolute(directory)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error(
			"Game: cannot write %s: %s" % [path, error_string(FileAccess.get_open_error())]
		)
		return
	var template := {
		"flow_rating_1to5": null,
		"urge_to_continue_1to5": null,
		"notes": "",
	}
	file.store_string(JSON.stringify(template, "\t"))
