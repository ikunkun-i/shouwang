class_name BossDirector
extends WaveDirector
## 第四关只有一场Boss战。复用普通敌人的事实回调；不发放奖励。
var boss: PirateBoss
var tuning := BossData.new()
var random_seed := 4702
func start() -> void:
	if running or finished: return
	assert(track!=null and track.has_route(0) and bases.size()==1)
	running = true
	wave_index = 0
	if events!=null: events.publish(&"wave_started",{"wave":1,"total":1})
	boss = PirateBoss.new()
	boss.name = "海盗头领"
	boss.setup(track,tuning,random_seed)
	boss.tower_source = tower_source
	boss.on_killed = enemy_killed
	boss.on_arrived = boss_arrived
	boss.summon = spawn_reinforcement
	enemies.append(boss)
	enemy_parent.add_child(boss)

func spawn_reinforcement(kind: String, at: float) -> void:
	if finished: return
	var enemy := spawn_enemy(kind,0)
	enemy.progress = at
	enemy.position = track.sample(0,at)

func boss_arrived(enemy: BattleEnemy) -> void:
	enemies.erase(enemy)
	if not finished:
		bases[0].destroy_remaining_points()

func _physics_process(delta: float) -> void:
	if not running or finished: return
	elapsed += delta
	# Boss被击杀后仍需清理召唤物，不能提前结算胜利。
	if live_enemies().is_empty(): finish(true)
