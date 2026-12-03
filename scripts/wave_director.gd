class_name WaveDirector
extends Node
var waves: Array[WaveData] = []
var enemies: Array[BattleEnemy] = []
var bases: Array[BattleBase] = []
var track: BattleTrack
var enemy_parent: Node2D
var tower_source: Callable
var events: CombatEvents
var wave_index := -1
var elapsed := 0.0
var pending: Array[Dictionary] = []
var cursor := 0
var waiting := 0.0
var running := false
var finished := false
var killed := 0
var leaked := 0
var serial := 0
var on_finished: Callable

func live_enemies() -> Array[BattleEnemy]:
	return enemies.filter(func(enemy: BattleEnemy) -> bool: return is_instance_valid(enemy) and not enemy.dead)

func start() -> void:
	if running or finished or waves.is_empty():
		return
	running = true
	begin_next_wave()

func begin_next_wave() -> void:
	wave_index += 1
	elapsed = 0.0
	cursor = 0
	waiting = 0.0
	pending = waves[wave_index].schedule()
	if events != null:
		events.publish(&"wave_started", {"wave": wave_index + 1, "total": waves.size()})

func _physics_process(delta: float) -> void:
	if not running or finished:
		return
	elapsed += delta
	while cursor < pending.size() and float(pending[cursor].time) <= elapsed:
		spawn_enemy(String(pending[cursor].kind), int(pending[cursor].route), StringName(pending[cursor].get("variant", "")))
		cursor += 1
	if cursor == pending.size() and live_enemies().is_empty():
		if wave_index == waves.size() - 1:
			finish(true)
		else:
			waiting += delta
			if waiting >= waves[wave_index].delay_after_wave:
				begin_next_wave()

func spawn_enemy(kind: String, route_id: int, variant: StringName = &"") -> BattleEnemy:
	if not track.has_route(route_id, variant):
		push_error("波次引用不存在的航路/分支：%d / %s" % [route_id, variant])
		return null
	var enemy := preload("res://scenes/battle/enemy/enemy.tscn").instantiate() as BattleEnemy
	serial += 1
	enemy.name = "敌人%d" % serial
	enemy.configure(EnemyData.make(kind), route_id, track, variant)
	enemy.tower_source = tower_source
	enemy.on_killed = enemy_killed
	enemy.on_arrived = enemy_arrived
	enemies.append(enemy)
	enemy_parent.add_child(enemy)
	return enemy

func enemy_killed(enemy: BattleEnemy) -> void:
	enemies.erase(enemy)
	killed += 1
	# 只产出击杀事实，不在 P1 发放 50 费用。
	if events != null:
		events.publish(&"enemy_killed", {"enemy_id": enemy.name, "kind": enemy.data.kind, "route": enemy.route_id})

func enemy_arrived(enemy: BattleEnemy) -> void:
	enemies.erase(enemy)
	leaked += 1
	bases[enemy.route_id].receive_leak()

func base_destroyed(_base: BattleBase) -> void:
	# 测试规则：任一基地失守即失败。只发布一次终局事实。
	finish(false)

func finish(won: bool) -> void:
	if finished:
		return
	finished = true
	running = false
	if events != null:
		events.publish(&"station_cleared" if won else &"station_failed", {"wave": wave_index + 1})
	if on_finished.is_valid():
		on_finished.call(won)
