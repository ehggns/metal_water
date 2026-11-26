class_name Hud
extends CanvasLayer
## The human player's screen: XP bar, timer, level, SOS pointers, end message,
## level-up menu and the debug text (`--debug-hud`). It changes the arena only
## through the level-up menu.

@onready var xp_bar: ProgressBar = $XPBar
@onready var run_status: Label = $RunStatus
@onready var extraction_time: Label = $ExtractionTime
@onready var debug_text: Label = $HUD
@onready var specialist_stats: Label = $SpecialistStats
@onready var center_message: Label = $CenterMessage
@onready var sos_pointer: Label = $SOSPointer

var arena: Arena
var run_duration := Arena.RUN_DURATION
var director_name := "baseline"
var save_note := ""

var upgrade_panel: PanelContainer
var upgrade_title: Label
var upgrade_buttons: Array[Button] = []
var selected_upgrade := 0
var _shown_upgrade_count := 0
var sos_pointers: Array[Label] = []


func _ready() -> void:
	xp_bar.draw.connect(_draw_xp_border)
	debug_text.visible = OS.get_cmdline_user_args().has("--debug-hud")
	specialist_stats.visible = debug_text.visible
	_build_upgrade_menu()
	sos_pointers.append(sos_pointer)
	for index in range(1, Squad.SOS_POSITIONS.size()):
		var pointer := sos_pointer.duplicate() as Label
		add_child(pointer)
		sos_pointers.append(pointer)


func _draw_xp_border() -> void:
	xp_bar.draw_rect(Rect2(Vector2(0.125, 0.125), xp_bar.size - Vector2(0.25, 0.25)), Color(0.94, 0.82, 0.38, 1), false, 0.25, true)


## Updates every label from the arena. Builds the debug text only when it is visible.
func refresh() -> void:
	var p := arena.player
	xp_bar.max_value = p.xp_to_next_level()
	xp_bar.value = p.xp
	var remaining := maxi(0, ceili(run_duration - arena.run_time))
	extraction_time.text = "EXTRACTION %02d:%02d" % [remaining / 60, remaining % 60]
	run_status.text = "LEVEL %d" % p.level
	center_message.text = ""
	if not arena.alive:
		center_message.text = (
			"MISSION COMPLETE\nEXTRACTION SECURED\n\nPRESS R TO RESTART"
			if arena.won
			else "MISSION FAILED\nOPERATOR DOWN\n\nPRESS R TO RESTART"
		)
	if debug_text.visible:
		_refresh_debug(remaining)


func _refresh_debug(remaining: int) -> void:
	var p := arena.player
	debug_text.text = "EXTRACTION %02d:%02d\nLevel %d\nSquad %d/3\nHostiles %d\nHP %.1f / %.0f\nXP %.1f / %.0f\nMove speed %.1f px/s\nPickup radius %.0f px\nAttract radius %.0f px" % [
		remaining / 60, remaining % 60, p.level, arena.squad.size(),
		arena.enemies_root.get_child_count(), p.hp, p.max_hp, p.xp,
		p.xp_to_next_level(), p.speed,
		p.pickup_radius, XPOrb.MAGNET_RADIUS,
	]
	debug_text.text += "\nXP gain %.2f%%\nArmor %.2f%%\nLuck %d/6 (+%.1fpp drops)" % [p.xp_gain, p.armor, p.luck, p.luck * 2.5]
	var s := arena.spawner
	debug_text.text += "\nDirector %s: spawn ×%.2f, HP ×%.2f, speed ×%.2f, XP ×%.2f ±%.2f, jackpot %.0f%%" % [
		director_name, s.spawn_mult, s.enemy_hp_mult, s.enemy_speed_mult,
		s.xp_drop_size, s.xp_drop_variance, s.jackpot_prob * 100.0,
	]
	debug_text.text += "\n\nASSAULT\nAim: Movement direction\nDamage %.2f to %.2f\nBurst cooldown %.2f s\nRange %.2f px\nBullet speed %.2f px/s\nBurst %d bullets\nShot gap %.4f s\nFire ready in %.2f s\nBody radius %.0f px" % [
		p.damage_min, p.damage_max, p.fire_interval * 2.0,
		p.burst_range, p.projectile_speed,
		p.burst_size, p.burst_shot_interval,
		p._fire_cooldown, Player.RADIUS,
	]
	specialist_stats.text = ""
	for member in arena.squad.specialists:
		if not member.is_following():
			continue
		var weapon: Dictionary = member.weapon
		var aim := "Closest enemy" if member.role == Squadmate.Role.SNIPER else "Random aim"
		specialist_stats.text += "%s\nAim: %s\nDamage %.2f to %.2f%s\nAttack cooldown %.2f s\nRange %.2f px\nBullet speed %.2f px/s\nFire ready in %.2f s\nMove speed %.1f px/s\nBody radius %.0f px" % [
			weapon["name"].to_upper(), aim, weapon["damage_min"], weapon["damage_max"],
			"/pellet" if member.role == Squadmate.Role.ENGINEER else "", weapon["interval"],
			weapon["range"], weapon["speed"], member._fire_cooldown,
			p.speed, member.radius,
		]
		match member.role:
			Squadmate.Role.SNIPER:
				specialist_stats.text += "\nPiercing: %d enemies per bullet" % weapon["hits"]
			Squadmate.Role.ENGINEER:
				specialist_stats.text += "\nPellets %d\nSpread %.2f°\nKnockback %.2f px/blast" % [weapon["pellets"], weapon["spread"], weapon["knockback"]]
			Squadmate.Role.MEDIC:
				specialist_stats.text += "\nHeal amount %.2f HP\nHeal cooldown %.2f s\nHeal ready in %.2f s" % [member.heal_amount, member.heal_interval, member.heal_cooldown]
		specialist_stats.text += "\n\n"
	if p.heal_flash > 0.0:
		debug_text.text += "\nMEDIC  HEAL"
	if not arena.alive:
		debug_text.text += "\n%s" % save_note


## Places one screen-edge marker toward each waiting SOS specialist.
func update_sos_pointers() -> void:
	for index in sos_pointers.size():
		var pointer := sos_pointers[index]
		pointer.visible = arena.alive and arena.squad.size() < 3 and index < arena.squad.specialists.size()
		if not pointer.visible:
			continue
		var recruit: Squadmate = arena.squad.specialists[index]
		pointer.visible = recruit.is_waiting()
		if not pointer.visible:
			continue
		pointer.text = "◆ SOS " + Squadmate.WEAPONS[recruit.role]["name"].to_upper()
		pointer.size = pointer.get_minimum_size()
		var viewport_size := get_viewport().get_visible_rect().size
		var offset := recruit.position - arena.player.position
		var half_bounds := viewport_size * 0.5 - pointer.size * 0.5 - Vector2(8, 28)
		var marker_scale := minf(
			1.0,
			minf(
				half_bounds.x / maxf(absf(offset.x), 0.001),
				half_bounds.y / maxf(absf(offset.y), 0.001),
			),
		)
		pointer.position = viewport_size * 0.5 + offset * marker_scale - pointer.size * 0.5


func _build_upgrade_menu() -> void:
	upgrade_panel = PanelContainer.new()
	upgrade_panel.name = &"UpgradePanel"
	upgrade_panel.position = Vector2(90, 58)
	upgrade_panel.size = Vector2(460, 244)
	upgrade_panel.z_index = 50
	var background := StyleBoxFlat.new()
	background.bg_color = Color("151d22")
	background.border_color = Color("ffd166")
	background.set_border_width_all(2)
	background.set_content_margin_all(12)
	upgrade_panel.add_theme_stylebox_override(&"panel", background)
	add_child(upgrade_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 8)
	upgrade_panel.add_child(column)
	upgrade_title = Label.new()
	upgrade_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	upgrade_title.add_theme_font_size_override(&"font_size", 18)
	upgrade_title.add_theme_color_override(&"font_color", Color("ffd166"))
	column.add_child(upgrade_title)
	for index in 3:
		var button := Button.new()
		button.custom_minimum_size = Vector2(430, 48)
		button.add_theme_font_size_override(&"font_size", 13)
		button.pressed.connect(_choose_upgrade.bind(index))
		button.focus_entered.connect(func(): selected_upgrade = index)
		column.add_child(button)
		upgrade_buttons.append(button)
	var instructions := Label.new()
	instructions.text = "WASD / ARROWS  SELECT     SPACE / ENTER  CONFIRM"
	instructions.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	instructions.add_theme_font_size_override(&"font_size", 11)
	column.add_child(instructions)
	upgrade_panel.hide()


## Shows the level-up menu while the arena offers choices; hides it otherwise.
func refresh_upgrade_menu() -> void:
	if arena.upgrade_choices.is_empty() or not arena.alive:
		upgrade_panel.hide()
		_shown_upgrade_count = 0
		return
	if upgrade_panel.visible and _shown_upgrade_count == arena.pending_upgrades:
		return
	_shown_upgrade_count = arena.pending_upgrades
	upgrade_panel.show()
	selected_upgrade = 0
	upgrade_title.text = "LEVEL %d · CHOOSE AN UPGRADE" % (arena.player.level - arena.pending_upgrades + 1)
	for index in upgrade_buttons.size():
		upgrade_buttons[index].visible = index < arena.upgrade_choices.size()
		if upgrade_buttons[index].visible:
			upgrade_buttons[index].text = arena.upgrade_choices[index]["text"]
	upgrade_buttons[0].grab_focus()


func _input(event: InputEvent) -> void:
	if not is_instance_valid(upgrade_panel) or not upgrade_panel.visible:
		return
	if event.is_action_pressed("move_up") or event.is_action_pressed("move_left"):
		selected_upgrade = posmod(selected_upgrade - 1, arena.upgrade_choices.size())
	elif event.is_action_pressed("move_down") or event.is_action_pressed("move_right"):
		selected_upgrade = (selected_upgrade + 1) % arena.upgrade_choices.size()
	elif event.is_action_pressed("ui_accept"):
		_choose_upgrade(selected_upgrade)
		get_viewport().set_input_as_handled()
		return
	else:
		return
	upgrade_buttons[selected_upgrade].grab_focus()
	get_viewport().set_input_as_handled()


func _choose_upgrade(index: int) -> void:
	arena.choose_upgrade(index)
	refresh_upgrade_menu()
	refresh()
