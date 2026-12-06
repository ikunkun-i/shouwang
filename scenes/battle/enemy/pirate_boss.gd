class_name PirateBoss
extends BattleEnemy
## 海盗头领：复用敌人的受击、路径和塔索敌接口；不复用停步攻击逻辑。
signal skill_used(kind: String, points: Array[Vector2])
var tuning := BossData.new()
var phase := 1
var overclock_left := 0.0
var entered := false
var summon_left := 0.0
var gun_left := 0.0
var crush_left := 0.0
var destroy_left := 0.0
var gun_remaining := 0.0
var gun_tick_left := 0.0
var gun_targets: Array[BattleTower] = []
var summon: Callable
var rng := RandomNumberGenerator.new()

func setup(route_track: BattleTrack, config: BossData, seed_value: int) -> void:
	tuning = config
	var stats := EnemyData.new()
	stats.kind = "Boss"
	stats.display_name = "海盗头领"
	stats.max_health = tuning.max_health
	stats.speed = tuning.speed
	stats.ignores_blocking = true
	configure(stats, 0, route_track)
	rng.seed = seed_value
	summon_left = tuning.summon_interval
	gun_left = tuning.gun_interval
	crush_left = tuning.crush_interval
	destroy_left = tuning.destroy_interval

func living_towers(radius: float = INF) -> Array[BattleTower]:
	var result: Array[BattleTower] = []
	if tower_source.is_valid():
		for tower: BattleTower in tower_source.call():
			if is_instance_valid(tower) and not tower.dead and tower.position.distance_to(position) <= radius:
				result.append(tower)
	return result

func shuffled_towers(radius: float) -> Array[BattleTower]:
	var result := living_towers(radius)
	for i in range(result.size()-1, 0, -1):
		var j := rng.randi_range(0, i)
		var item := result[i]
		result[i] = result[j]
		result[j] = item
	return result

func entrance_sweep() -> void:
	if entered: return
	entered = true
	var points: Array[Vector2] = []
	for tower in living_towers():
		points.append(tower.position)
		# 百分比扣血统一按塔最大生命，用户于12/05确认。
		tower.take_damage(tower.data.max_health * tuning.percent_damage, true)
	skill_used.emit("登场扫射", points)

func summon_reinforcements() -> void:
	if not summon.is_valid(): return
	var at := maxf(0.0, progress - tuning.summon_behind)
	for i in range(rng.randi_range(3,4)):
		var pool := ["A","A","B"] if phase==1 else ["A","C","N"]
		summon.call(pool[rng.randi_range(0,2)], maxf(0.0, at-i*30.0))
	var points: Array[Vector2] = [track.sample(0,at)]
	skill_used.emit("殊死一搏", points)

func enter_second_phase() -> void:
	if phase == 2: return
	# 40%阈值只触发一次，回血后也不退回第一阶段；先超频再进入二阶段。
	health = minf(data.max_health, health + data.max_health*tuning.heal_fraction)
	overclock_left = tuning.overclock_duration
	phase = 2
	var points: Array[Vector2] = [position]
	skill_used.emit("超频", points)
	discard_equipment()

func accepts_negative_effects() -> bool:
	# 为未来 P2 地块减速/毒等接入提供明确查询；不伪造尚未接入的技能系统。
	return overclock_left <= 0.0

func discard_equipment() -> void:
	# 临时触发策略：二阶段开始弃置一次，封锁本关剩余时间；已有塔位不受影响。
	health = maxf(1.0, health-data.max_health*tuning.discard_fraction)
	var available: Array[Vector2] = []
	for i in range(track.slots.size()):
		var p := track.slots[i]
		if track.is_available(i) and not track.blocked_cells.has(p) and p.distance_to(position)<=tuning.seal_radius:
			available.append(p)
	var points: Array[Vector2] = []
	for i in range(mini(rng.randi_range(3,4), available.size())):
		var index := rng.randi_range(0,available.size()-1)
		var p := available[index]
		available.remove_at(index)
		track.blocked_cells.append(p)
		points.append(p)
	skill_used.emit("弃置封锁", points)

func crush() -> void:
	var points: Array[Vector2] = []
	for tower in living_towers():
		var offset := (tower.position-position).abs()
		# 3×3 是中心对齐的90×90方形，不是半径90的圆。
		if offset.x<=45.0 and offset.y<=45.0:
			points.append(tower.position)
			tower.take_damage(tower.data.max_health*tuning.percent_damage, true)
	skill_used.emit("碾压",points)

func demolish() -> void:
	var candidates := shuffled_towers(tuning.destroy_radius)
	var points: Array[Vector2] = []
	if not candidates.is_empty():
		points.append(candidates[0].position)
		candidates[0].take_damage(tuning.destroy_damage)
	skill_used.emit("摧毁",points)

func gun_tick_damage() -> void:
	art_attack = 0.35
	# 每次射击清理被其它攻击销毁的引用，最多三座；被消灭后补选新目标。
	gun_targets = gun_targets.filter(func(t) -> bool: return is_instance_valid(t) and not t.dead)
	for tower in shuffled_towers(tuning.gun_radius):
		if gun_targets.size() >= 3: break
		if not gun_targets.has(tower): gun_targets.append(tower)
	var points: Array[Vector2] = []
	for tower in gun_targets:
		points.append(tower.position)
		tower.take_damage(tuning.gun_damage)
	skill_used.emit("机枪",points)

func _physics_process(delta: float) -> void:
	if dead or data == null: return
	art_moving = false
	art_attack = maxf(0.0,art_attack-delta)
	if update_status(delta): return
	art_time += delta
	entrance_sweep()
	hit_flash = maxf(0.0,hit_flash-delta)
	overclock_left = maxf(0.0,overclock_left-delta)
	summon_left -= delta
	gun_left -= delta
	if summon_left<=0:
		summon_reinforcements()
		summon_left += tuning.summon_interval
	if gun_left<=0:
		gun_remaining = tuning.gun_duration
		gun_tick_left = 0.0
		gun_targets.clear()
		gun_left += tuning.gun_interval
	if gun_remaining>0:
		gun_remaining -= delta
		gun_tick_left -= delta
		if gun_tick_left<=0:
			gun_tick_damage()
			gun_tick_left += tuning.gun_tick
	if phase==2:
		crush_left -= delta
		destroy_left -= delta
		if crush_left<=0:
			crush()
			crush_left += tuning.crush_interval
		if destroy_left<=0:
			demolish()
			destroy_left += tuning.destroy_interval
	# 位移始终乘delta，无阻挡、无停步；视觉投影完全不参与路径距离。
	move_along_route(tuning.speed*slow_factor*delta*(tuning.speed_multiplier if overclock_left>0 else 1.0))
	queue_redraw()

func take_damage(amount: float, _special: bool = false) -> void:
	if dead: return
	health = maxf(0.0,health-maxf(0.0,amount))
	hit_flash = 0.1
	if phase==1 and health<=data.max_health*tuning.phase_threshold:
		enter_second_phase()
	if health<=0:
		dead = true
		CombatArt.death(self,false)
		if on_killed.is_valid(): on_killed.call(self)
		queue_free()
	queue_redraw()
