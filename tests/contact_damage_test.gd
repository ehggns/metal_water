extends SceneTree
## Contact damage still applies at the crowd solver's floating-point boundary.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var arena := (load("res://scenes/arena.tscn") as PackedScene).instantiate() as Arena
	root.add_child(arena)
	arena.set_physics_process(false)
	var scrapper := Enemy.new()
	scrapper.setup(arena.player, 1.0, 1.0, Enemy.Kind.SCRAPPER)
	arena.enemies_root.add_child(scrapper)
	var misses := 0
	var cases := 0
	var worst_gap := 0.0
	for origin in [Vector2.ZERO, Vector2(520, 0), Vector2(1000.5, -700.3), Vector2(10000, -10000)]:
		arena.player.position = origin
		for angle in range(0, 360, 5):
			arena.player.hp = 100.0
			scrapper.position = origin + Vector2.from_angle(deg_to_rad(angle)) * (Player.RADIUS + scrapper.radius)
			scrapper.tick(1.0 / 60.0)
			Crowd.separate(arena.enemies_root.get_children(), arena.squad.collision_circle())
			worst_gap = maxf(worst_gap, scrapper.position.distance_to(origin) - Player.RADIUS - scrapper.radius)
			arena.combat.resolve_contact(1.0 / 60.0)
			cases += 1
			if not is_equal_approx(arena.player.hp, 100.0 - scrapper.damage / 60.0):
				misses += 1
	arena.player.position = Vector2.ZERO
	arena.player.hp = 100.0
	scrapper.position = Vector2(Player.RADIUS + scrapper.radius + 0.1, 0)
	arena.combat.resolve_contact(1.0)
	var false_hit := arena.player.hp != 100.0
	print("contact_damage_test: missed=%d/%d worst_boundary_gap=%.8f false_hit=%s" % [misses, cases, worst_gap, false_hit])
	arena.free()
	quit(1 if misses > 0 or false_hit else 0)
