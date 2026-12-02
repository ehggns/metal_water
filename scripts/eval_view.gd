extends Node2D
## The window of an evaluation run. The camera follows the player, and a label
## shows the director, the time, HP, the squad and the six Spawner levers.

@onready var arena: Arena = $DirArena0
@onready var director: DirectorAgent = $DirArena0/Director
@onready var camera: Camera2D = $Camera2D
@onready var label: Label = $CanvasLayer/Label


func _process(_delta: float) -> void:
	var p := arena.player
	camera.position = p.position
	var lines := [
		"director  %s" % director.objective_name,
		"time  %.0f s" % arena.run_time,
		"HP  %.0f%%" % (100.0 * p.hp / p.max_hp),
		"squad  %d" % arena.squad.size(),
		"",
	]
	for lever in Spawner.LEVERS:
		lines.append("%s  %.2f" % [lever["info"], arena.spawner.get(lever["prop"])])
	label.text = "\n".join(lines)
