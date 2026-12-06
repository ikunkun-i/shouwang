class_name BattleEnemy
extends Node2D
const HALF_SIZE := 12.5
var data: EnemyData
var health: float
var track: BattleTrack
var route_id: int
var route_variant: StringName = &""
var progress := 0.0
var tower_source: Callable
var on_killed: Callable
var on_arrived: Callable
var dead := false
var target: BattleTower
var scan_time := 0.0
var cooldown := 0.0
var hit_flash := 0.0
var blocked := false
var blocking_tower: BattleTower
var blink_used := false
var blink_flash := 0.0
var blink_from := Vector2.ZERO
var frozen_left := 0.0
var slow_left := 0.0
var slow_factor := 1.0

func configure(stats: EnemyData, route: int, route_track: BattleTrack, variant: StringName = &"") -> void:
	data = stats
	health = data.max_health
	route_id = route
	route_variant = variant
	track = route_track
	position = track.sample(route_id, 0.0, route_variant)
	cooldown = data.attack_interval

func remaining_distance() -> float:
	return maxf(0.0, track.route_length(route_id, route_variant) - progress)

func can_attack(tower: BattleTower) -> bool:
	# 检测圆心是实际 25×25 判定框中心，1 格 = 30 单位。
	if not is_instance_valid(tower) or tower.dead: return false
	if data.kind == "N" and (tower.position-position).dot(track.direction_at(route_id,progress,route_variant)) < -0.001: return false
	return position.distance_to(tower.position) <= data.attack_radius + 0.001

func select_target() -> void:
	target = null
	if not tower_source.is_valid():
		return
	var best := INF
	var forward := track.direction_at(route_id, progress, route_variant)
	for tower: BattleTower in tower_source.call():
		if not can_attack(tower):
			continue
		# 待确认排序的测试策略：前方优先，再按欧氏距离，平局按塔序号。
		var offset := tower.position - position
		var score := offset.length() + (10000.0 if offset.dot(forward) < -0.001 else 0.0)
		if score < best or (is_equal_approx(score, best) and target != null and tower.name.naturalnocasecmp_to(target.name) < 0):
			best = score
			target = tower

func _physics_process(delta: float) -> void:
	if dead or data == null:
		return
	blink_flash = maxf(0.0,blink_flash-delta)
	if update_status(delta): return
	# 忍者先走到真实接触点，再尝试一次越塔；不在进入攻击范围时提前触发。
	if data.kind == "N" and not blink_used:
		move_along_route(data.speed*slow_factor*delta)
		if dead: return
		if blocked and try_blink():
			queue_redraw()
			return
		if not blocked:
			queue_redraw()
			return
	hit_flash = maxf(0.0, hit_flash - delta)
	scan_time += delta
	if scan_time >= 1.0 / 30.0:
		scan_time = fmod(scan_time, 1.0 / 30.0)
		select_target()
	# 测试口径：有可攻击塔时停步攻击；隐身只豁免阻挡，不豁免攻击行为。
	if is_instance_valid(target) and can_attack(target):
		cooldown -= delta
		if cooldown <= 0.0:
			target.take_damage(data.attack)
			cooldown = data.attack_interval
	else:
		cooldown = data.attack_interval
		move_along_route(data.speed * slow_factor * delta)
	queue_redraw()

func move_along_route(distance: float) -> void:
	blocked = false
	blocking_tower = null
	var remaining := distance
	while remaining > 0.00001 and not dead:
		var corner := track.next_corner_progress(route_id, progress, route_variant)
		var step := minf(remaining, corner - progress)
		if step <= 0.00001:
			arrive()
			return
		var direction := track.direction_at(route_id, progress, route_variant)
		var permitted := step
		if tower_source.is_valid():
			for tower: BattleTower in tower_source.call():
				if not is_instance_valid(tower) or tower.dead:
					continue
				if data.ignores_blocking and tower.data.kind != "D": continue
				var offset := tower.position - position
				var side := absf(offset.dot(Vector2(-direction.y, direction.x)))
				var forward := offset.dot(direction)
				# 塔宽30、敌宽25：横向偏移最多2.5才能完整重合25。
				# 沿运动轴预扫到接触点，避免大 delta 穿过塔。
				if side <= BattleTower.HALF_SIZE - HALF_SIZE + 0.001 and forward >= 0.0:
					var gap := maxf(0.0, forward - BattleTower.HALF_SIZE - HALF_SIZE)
					if gap <= permitted:
						permitted = gap
						blocked = true
						blocking_tower = tower
		progress += permitted
		position = track.sample(route_id, progress, route_variant)
		remaining -= permitted
		if remaining_distance() <= 0.0001:
			arrive()
			return
		if blocked:
			return

func take_damage(amount: float, special: bool = false) -> void:
	if dead:
		return
	# 测试护甲采用固定减伤；特殊伤害绕过护甲。正式公式待定。
	var applied := maxf(0.0, amount if special else amount - data.armor)
	health = maxf(0.0, health - applied)
	hit_flash = 0.1
	queue_redraw()
	if health <= 0.0:
		dead = true
		if on_killed.is_valid():
			on_killed.call(self)
		queue_free()

func arrive() -> void:
	if dead:
		return
	dead = true
	if on_arrived.is_valid():
		on_arrived.call(self)
	queue_free()

func _draw() -> void:
	if data == null:
		return
	var shade := Color({"A":"ed9a6c","B":"e7d778","C":"8fc8db","N":"c192ee"}.get(data.kind,"eeeeee")) if hit_flash <= 0 else Color.WHITE
	if data.invisible:
		shade.a = 0.45
	if data.invisible:
		draw_rect(Rect2(-12.5,-12.5,25,25), shade, false, 1.5)
	else:
		draw_rect(Rect2(-12.5,-12.5,25,25), shade)
	if data.kind == "B":
		draw_circle(Vector2.ZERO, 6, Color("22272c"))
	elif data.kind == "C":
		draw_line(Vector2(-7,-7), Vector2(7,7), shade, 1.5)
		draw_line(Vector2(-7,7), Vector2(7,-7), shade, 1.5)
	else:
		draw_rect(Rect2(-5,-5,10,10), Color("343b42"))
	draw_rect(Rect2(-12.5,-17,25*health/data.max_health,2), shade)
	draw_string(ThemeDB.fallback_font,Vector2(-4,4),data.kind,HORIZONTAL_ALIGNMENT_LEFT,-1,12,Color.BLACK)

func update_status(delta: float) -> bool:
	var was_frozen := frozen_left > 0.0
	frozen_left = maxf(0.0, frozen_left-delta)
	slow_left = maxf(0.0, slow_left-delta)
	if slow_left == 0: slow_factor = 1.0
	return was_frozen

func apply_freeze(duration: float) -> void:
	# 新手稿明确包括Boss；凝固优先于超频免控。
	frozen_left = maxf(frozen_left,duration)

func apply_slow(multiplier: float, duration: float) -> void:
	if has_method("accepts_negative_effects") and not call("accepts_negative_effects"): return
	slow_factor = minf(slow_factor,multiplier)
	slow_left = maxf(slow_left,duration)

func try_blink() -> bool:
	if data.kind != "N" or blink_used or frozen_left>0 or not is_instance_valid(blocking_tower): return false
	if not track.on_road(blocking_tower.position): return false
	# 沿路径弧长找出阻挡塔后的第一个完整空位，拐角也不切路、不改route_variant。
	var landing_progress := progress
	var limit := minf(track.route_length(route_id,route_variant)-1.0,progress+BattleTrack.CELL*3)
	while landing_progress < limit:
		landing_progress += 1.0
		var landing := track.sample(route_id,landing_progress,route_variant)
		var offset := (landing-blocking_tower.position).abs()
		if offset.x<HALF_SIZE+BattleTower.HALF_SIZE+0.1 and offset.y<HALF_SIZE+BattleTower.HALF_SIZE+0.1: continue
		for tower: BattleTower in tower_source.call():
			if not is_instance_valid(tower) or tower.dead or tower==blocking_tower: continue
			var gap := (landing-tower.position).abs()
			if gap.x<27.6 and gap.y<27.6: return false
		blink_from = position
		progress = landing_progress
		position = landing
		blink_used = true
		blink_flash = 0.7
		blocked = false
		target = null
		return true
	return false
