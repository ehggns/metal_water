class_name Squad
extends RefCounted
## The squad rules: the three SOS specialists, rescue, following the leader, Medic
## healing and the shared HP pool. At most MAX_SIZE members, the leader included.

const MAX_SIZE := 3
const SQUAD_HP_BAR_Y := 48.0
## SOS spots by Squadmate.Role: Sniper east, Engineer north, Medic south.
const SOS_POSITIONS: Array[Vector2] = [
	Vector2(520.0, 0.0),
	Vector2(0.0, -520.0),
	Vector2(0.0, 520.0),
]

var specialists: Array[Node2D] = []

var _arena: Arena


func _init(arena: Arena) -> void:
	_arena = arena


## Replaces the specialists with three new ones at their SOS spots.
func reset() -> void:
	specialists.clear()
	for role in Squadmate.Role.size():
		var recruit := Squadmate.new()
		recruit.name = Squadmate.WEAPONS[role]["name"]
		_arena.squad_root.add_child(recruit)
		recruit.setup(SOS_POSITIONS[role], role)
		specialists.append(recruit)


## The leader plus the following specialists.
func size() -> int:
	var following := 0
	for squadmate in specialists:
		if is_instance_valid(squadmate) and squadmate.is_following():
			following += 1
	return 1 + following


## The following specialists, in role order.
func following() -> Array[Node2D]:
	var members: Array[Node2D] = []
	for member in specialists:
		if member.is_following():
			members.append(member)
	return members


## The nearest specialist that can still join, or null when the squad is full.
func nearest_waiting(from: Vector2) -> Node2D:
	if size() >= MAX_SIZE:
		return null
	var best: Node2D = null
	var best_distance := INF
	for squadmate in specialists:
		var distance := from.distance_squared_to(squadmate.position)
		if squadmate.is_waiting() and distance < best_distance:
			best = squadmate
			best_distance = distance
	return best


## Moves followers with the leader and advances rescues: the leader must stand
## still within reach for RESCUE_DURATION seconds.
func update(delta: float) -> void:
	var player := _arena.player
	for squadmate in specialists:
		if squadmate.is_following():
			squadmate.tick(delta, player.position, player.controller.move_action)
			continue
		var rescuing: bool = (
			size() < MAX_SIZE and player.controller.move_action.is_zero_approx()
			and player.position.distance_squared_to(squadmate.position)
			<= (Player.RADIUS + Squadmate.RECRUIT_RADIUS) ** 2.0
		)
		var rescue_time: float = squadmate.rescue_time + delta if rescuing else 0.0
		if rescue_time != squadmate.rescue_time:
			squadmate.rescue_time = rescue_time
			squadmate.queue_redraw()
		if squadmate.rescue_time >= Squadmate.RESCUE_DURATION:
			squadmate.squad_slot = size() - 1
			squadmate.recruit()
			squadmate.joining = true
			squadmate.rescue_time = 0.0
	var bar_y := SQUAD_HP_BAR_Y if size() > 1 else Player.HP_BAR_Y
	if bar_y != player.health_bar_y:
		player.health_bar_y = bar_y
		player.queue_redraw()


## A following Medic heals the shared HP when its cooldown is ready.
func heal(squadmate: Squadmate) -> void:
	var player := _arena.player
	if (
		not _arena.alive or player.is_dead() or not squadmate.is_following()
		or squadmate.role != Squadmate.Role.MEDIC or squadmate.heal_cooldown > 0.0
		or player.hp >= player.max_hp
	):
		return
	player.hp = minf(player.max_hp, player.hp + squadmate.heal_amount)
	player.heal_flash = Squadmate.HEAL_FLASH_DURATION
	player.queue_redraw()
	squadmate.heal_cooldown = squadmate.heal_interval
	squadmate.heal_flash = Squadmate.HEAL_FLASH_DURATION
	squadmate.queue_redraw()


## The members that enemies can hit: the leader and following specialists.
func damage_targets() -> Array[Node2D]:
	var targets: Array[Node2D] = [_arena.player]
	for member in specialists:
		if member.is_following() and not member.is_queued_for_deletion():
			targets.append(member)
	return targets


## Takes `amount` from the shared HP; the hit member blinks.
func damage(member: Node2D, amount: float) -> void:
	_arena.player.take_damage(amount)
	if amount > 0.0:
		member.flash_hit()


## The circle around the whole squad that enemies cannot enter: x, y = center, z = radius.
func collision_circle() -> Vector3:
	var extent := Rect2(Vector2.ZERO, Vector2.ZERO)
	for member in specialists:
		if member.is_following():
			extent = extent.expand(member.squad_position(Vector2.ZERO))
	var center := extent.get_center()
	var radius := center.length() + Player.RADIUS
	for member in specialists:
		if member.is_following():
			radius = maxf(radius, center.distance_to(member.squad_position(Vector2.ZERO)) + Player.RADIUS)
	var leader := _arena.player.position
	return Vector3(leader.x + center.x, leader.y + center.y, radius)
