class_name BattleTower
extends Node2D
const HALF_SIZE := 15.0
var data: TowerData
var health: float
var base_data: TowerData
var haste_left := 0.0
var haste_multiplier := 1.0
var facing := Vector2.RIGHT
var slot_id: int = -1
var enemy_source: Callable
var on_destroyed: Callable
var target: BattleEnemy
var scan_time := 0.0
var cooldown := 0.0
var flash := 0.0
var last_hit := Vector2.ZERO
var dead := false
var hit_flash := 0.0

func configure(stats: TowerData, direction: Vector2) -> void:
	base_data = stats.duplicate()
	data = stats.duplicate()
	health = data.max_health
	refresh_upgrades()
	facing = direction
	# 锁定后等待完整攻击间隔，不在刚落地时立即攻击。
	cooldown = data.attack_interval

func _ready() -> void:
	var bus := get_node_or_null("/root/SignalBus")
	if bus != null: bus.upgrade_purchased.connect(_on_upgrade)

func _on_upgrade(_id: StringName, _tier: int) -> void:
	refresh_upgrades()

func refresh_upgrades() -> void:
	if base_data == null: return
	var ratio := health / data.max_health if data.max_health > 0 else 1.0
	var shop := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Shop")
	var m: Dictionary = shop.get_tower_upgrade_multipliers() if shop != null else {}
	data.attack = base_data.attack * float(m.get("attack",1.0))
	data.special_damage = base_data.special_damage * float(m.get("attack",1.0))
	data.max_health = base_data.max_health * float(m.get("hp",1.0))
	data.attack_interval = base_data.attack_interval / float(m.get("attack_speed",1.0)) / haste_multiplier
	health = data.max_health * ratio
	cooldown = minf(cooldown, data.attack_interval)

func apply_haste(multiplier: float, duration: float) -> void:
	haste_multiplier = maxf(haste_multiplier, multiplier)
	haste_left = maxf(haste_left, duration)
	refresh_upgrades()

func in_range(point: Vector2) -> bool:
	var offset := point - position
	match data.kind:
		"A":
			var forward := offset.dot(facing)
			var side := absf(offset.dot(Vector2(-facing.y, facing.x)))
			return forward >= -HALF_SIZE and side <= data.ray_width * 0.5
		"D":
			return absf(offset.x) <= 28.0 and absf(offset.y) <= 28.0
		"C":
			# 3×3 方格不是半径 90 的圆；以敌人中心判定。
			return absf(offset.x) <= data.box_size.x * 0.5 and absf(offset.y) <= data.box_size.y * 0.5
		_:
			return absf(offset.x) <= HALF_SIZE and absf(offset.y) <= HALF_SIZE

func can_target(enemy: BattleEnemy) -> bool:
	return is_instance_valid(enemy) and not enemy.dead and (not enemy.data.invisible or data.kind == "D") and in_range(enemy.position)

func select_target() -> void:
	target = null
	var best_distance := INF
	if not enemy_source.is_valid():
		return
	for enemy: BattleEnemy in enemy_source.call():
		if can_target(enemy) and enemy.remaining_distance() < best_distance:
			best_distance = enemy.remaining_distance()
			target = enemy

func _physics_process(delta: float) -> void:
	if dead or data == null:
		return
	if haste_left > 0:
		haste_left = maxf(0.0, haste_left-delta)
		if haste_left == 0:
			haste_multiplier = 1.0
			refresh_upgrades()
	flash = maxf(0.0, flash - delta)
	hit_flash = maxf(0.0,hit_flash-delta)
	queue_redraw()
	if data.attack <= 0.0:
		return
	if data.kind == "C":
		cooldown -= delta
		if cooldown <= 0.0:
			cooldown += data.attack_interval
			if enemy_source.is_valid():
				for enemy: BattleEnemy in enemy_source.call().duplicate():
					if is_instance_valid(enemy) and not enemy.dead and in_range(enemy.position):
						flash = 0.14
						enemy.take_damage(data.special_damage,true)
		queue_redraw()
		return
	scan_time += delta
	if scan_time >= 1.0 / 30.0:
		scan_time = fmod(scan_time, 1.0 / 30.0)
		select_target()
	# 目标可能已在两次扫描之间被其它塔击杀释放，必须在类型化调用前检查。
	if is_instance_valid(target) and can_target(target):
		cooldown -= delta
		if cooldown <= 0.0:
			attack_target()
			cooldown = data.attack_interval
	else:
		cooldown = data.attack_interval
	queue_redraw()

func attack_target() -> void:
	if not is_instance_valid(target) or not can_target(target):
		return
	last_hit = target.position - position
	flash = 0.14
	if data.kind in ["C", "D"]:
		# 主目标只负责触发；范围内隐身单位同样受击，不逐个索敌。
		# 未定口径的测试选择：不额外给主目标结算面板 1 点。
		for enemy: BattleEnemy in enemy_source.call().duplicate():
			if is_instance_valid(enemy) and not enemy.dead and in_range(enemy.position):
				enemy.take_damage(data.special_damage if data.kind == "C" else data.attack, data.kind == "C")
	else:
		target.take_damage(data.attack, false)

func take_damage(amount: float, bypass_armor: bool = false) -> void:
	if dead:
		return
	hit_flash = 0.25
	health = maxf(0.0, health - maxf(0.0, amount - (0.0 if bypass_armor else data.armor)))
	queue_redraw()
	if health <= 0.0:
		dead = true
		CombatArt.death(self,true)
		if on_destroyed.is_valid():
			on_destroyed.call(self)
		queue_free()

func _draw() -> void:
	if data == null:
		return
	var dims: Vector2 = {"A":Vector2(36,43),"B":Vector2(31,40),"C":Vector2(30,54),"D":Vector2(34,28)}[data.kind]
	var offset := -facing*flash*18 if data.kind=="A" else Vector2.ZERO
	draw_texture_rect(CombatArt.tower_texture(data.kind),Rect2(Vector2(-dims.x/2,-dims.y*0.9)+offset,dims),false,Color(1.4,1.25,1.1) if hit_flash>0 else Color.WHITE)
	if hit_flash>0: draw_arc(Vector2(0,-15),19,PI,TAU,24,Color(0.4,0.85,1,hit_flash*3),2,true)
	if flash>0:
		if data.kind in ["C","D"]: draw_arc(Vector2.ZERO,45 if data.kind=="C" else 28,0,TAU,32,Color(0.3,0.9,1,flash*5),2,true)
		else: draw_line(Vector2(0,-20),last_hit,Color("ffe3a3"),2,true)
	draw_rect(Rect2(-11,5,22,2),Color("152229"))
	draw_rect(Rect2(-11,5,22*health/data.max_health,2),Color("79d6e6"))
