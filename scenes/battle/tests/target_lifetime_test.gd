extends SceneTree
## 复现目标在 30Hz 两次扫描之间被释放；不得向类型化函数传入 freed object。
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	var track := BattleTrack.new()
	track.routes = [PackedVector2Array([Vector2(90, 0), Vector2.ZERO])]
	root.add_child(track)
	var tower := BattleTower.new()
	tower.configure(TowerData.make("A"), Vector2.RIGHT)
	root.add_child(tower)
	tower.set_physics_process(false)
	var enemy := BattleEnemy.new()
	enemy.configure(EnemyData.make("A"), 0, track)
	tower.target = enemy
	enemy.free()
	tower._physics_process(0.001)
	tower.attack_target()
	var attacker := BattleEnemy.new()
	attacker.configure(EnemyData.make("A"), 0, track)
	root.add_child(attacker)
	attacker.set_physics_process(false)
	attacker.target = tower
	tower.free()
	attacker._physics_process(0.001)
	assert(attacker.progress > 0, "目标释放后敌人继续沿航路移动")
	attacker.queue_free()
	track.queue_free()
	await process_frame
	print("TARGET_LIFETIME failures=0")
	quit()
