class_name BattleSkills
extends Node
## P1技能执行层：不消费手牌、不扣费用。P2消费成功后发请求；失败则原信号退牌。
## 新手稿五张牌采用独立ID，不把旧六张牌静默替换成别的效果。
const PROFILES := {
	&"skill_heat": {"name":"高强散热", "duration":8.0, "speed":1.5},
	&"skill_corrosion": {"name":"锈蚀气体", "duration":8.0, "damage":75.0, "slow":0.6},
	&"skill_solidify": {"name":"凝固", "duration":3.0},
	&"skill_expand": {"name":"开辟"},
	&"skill_purify": {"name":"净化", "damage":1000.0},
}
var build: BuildSystem
var enemy_source: Callable
var active: Array[Dictionary] = []
var visuals: Array[Dictionary] = []
var enabled := true

func _ready() -> void:
	var bus := get_node_or_null("/root/SignalBus")
	if bus != null: bus.cell_skill_requested.connect(_cell_request)

func _cell_request(card_id: StringName, cell: Vector2i) -> void:
	var reason := cast(card_id,Vector2(cell)*BattleTrack.CELL)
	if reason != &"": get_node("/root/SignalBus").skill_request_rejected.emit(card_id,reason)

func enemies() -> Array:
	return enemy_source.call() if enemy_source.is_valid() else []

func in_box(point: Vector2, center: Vector2, size: Vector2) -> bool:
	var offset := (point-center).abs()
	return offset.x <= size.x*0.5 and offset.y <= size.y*0.5

func cast(card_id: StringName, point: Vector2) -> StringName:
	if not enabled or build == null or build.track == null: return &"battle_unavailable"
	if not PROFILES.has(card_id): return &"unsupported_skill"
	var center := point.snapped(Vector2.ONE*BattleTrack.CELL)
	if not build.track.grid_bounds.has_point(center): return &"outside_map"
	var profile: Dictionary = PROFILES[card_id]
	var size := Vector2(90,90)
	match card_id:
		&"skill_heat":
			size = Vector2(150,90)
			var affected := false
			for tower in build.live_towers():
				if in_box(tower.position,center,size):
					tower.apply_haste(profile.speed,profile.duration)
					affected = true
			if not affected: return &"no_target"
		&"skill_corrosion":
			# 同区域刷新时长，避免重叠区域重复结算；伤害每秒一跳。
			var found := false
			for zone in active:
				if zone.center == center:
					zone.left = profile.duration
					found = true
			if not found: active.append({"center":center,"left":profile.duration,"tick":0.0})
		&"skill_solidify":
			var affected := false
			for enemy in enemies():
				if is_instance_valid(enemy) and not enemy.dead and in_box(enemy.position,center,size):
					enemy.apply_freeze(profile.duration)
					affected = true
			if not affected: return &"no_target"
		&"skill_expand":
			# 偶数范围以点击格为左上锚点；四格全部合法才整体执行。
			var cells: Array[Vector2] = []
			for offset in [Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN,Vector2.ONE]:
				var p: Vector2 = center+offset*BattleTrack.CELL
				if not build.track.grid_bounds.has_point(p) or build.track.on_road(p,29.99): return &"invalid_terrain"
				if build.track.blocked_cells.has(p) or build.track.slots.has(p): return &"occupied"
				for tower in build.live_towers():
					if in_box(tower.position,p,Vector2.ONE*59.99): return &"occupied"
				cells.append(p)
			build.track.slots.append_array(cells)
			# 开辟得到的地块不要求战塔射线能朝向航路，其余塔可正常部署。
			for p in cells: build.track.expanded_cells.append(p)
			center += Vector2.ONE*15
			size = Vector2(60,60)
		&"skill_purify":
			# 以落点所在行列形成一格宽十字，延伸至地图边界，只伤害道路敌人。
			var affected := false
			for enemy in enemies().duplicate():
				if not is_instance_valid(enemy) or enemy.dead: continue
				var offset: Vector2 = (enemy.position-center).abs()
				if (offset.x<=15 or offset.y<=15) and build.track.on_road(enemy.position):
					enemy.take_damage(profile.damage,true)
					affected = true
			if not affected: return &"no_target"
	visuals.append({"center":center,"size":size,"id":card_id,"left":0.75})
	return &""

func _physics_process(delta: float) -> void:
	if not enabled: return
	for v in visuals: v.left -= delta
	visuals = visuals.filter(func(v): return v.left > 0)
	# 同类重叠毒区同一帧只伤一次，同类减速只取最强。
	var hit: Dictionary = {}
	for zone in active:
		var elapsed := minf(delta,zone.left)
		zone.left -= elapsed
		zone.tick += elapsed
		for enemy in enemies():
			if is_instance_valid(enemy) and not enemy.dead and in_box(enemy.position,zone.center,Vector2(90,90)):
				enemy.apply_slow(float(PROFILES[&"skill_corrosion"].slow),0.1)
		var ticks := int(zone.tick)
		zone.tick -= ticks
		if ticks > 0:
			for enemy in enemies().duplicate():
				if not is_instance_valid(enemy) or enemy.dead: continue
				if in_box(enemy.position,zone.center,Vector2(90,90)):
					hit[enemy] = maxi(int(hit.get(enemy,0)),ticks)
	for enemy in hit:
		if is_instance_valid(enemy) and not enemy.dead:
			if enemy.has_method("accepts_negative_effects") and not enemy.accepts_negative_effects(): continue
			enemy.take_damage(PROFILES[&"skill_corrosion"].damage*hit[enemy],true)
	active = active.filter(func(zone): return zone.left > 0)
