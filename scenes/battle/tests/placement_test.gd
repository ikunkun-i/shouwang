extends SceneTree
var failures := 0
var checks := 0
var charges := 0
var reports := 0
func _initialize() -> void:
	call_deferred("run")
func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(label)
func run() -> void:
	var battle = load("res://scenes/battle/battle_level_2.tscn").instantiate()
	battle.use_defenses = false
	battle.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(battle)
	var build: BuildSystem = battle.build
	var track: BattleTrack = battle.track
	var stats := TowerData.make("B")
	var point := Vector2(0,0)
	build.placement_result.changed.connect(func(): reports += 1)
	# 测试替身只计调用次数，不模拟P2余额或数值规则。
	build.debit = func(_stats):
		charges += 1
		check(build.try_build(point, stats) == null, "扣费同步回调重入必须被拒")
		return true
	check(build.try_build(Vector2(-1000,-1000), stats) == null, "地图外拒绝")
	check(build.placement_result.reason == &"outside_slot" and charges == 0, "非法位置不扣费且发布原因")
	var tower := build.try_build(point + Vector2(5,5), stats)
	check(tower != null and tower.position == point, "容差内空位吸附建塔")
	check(charges == 1 and build.towers.size() == 1, "合法建造只扣费一次")
	check(build.try_build(point, stats) == null, "占用位拒绝重复建造")
	check(build.placement_result.reason == &"occupied" and charges == 1, "占用拒绝不扣费")
	# 插入一个不同ID但与现有塔占地重叠的塔位，不能仅依赖占用ID。
	track.slots.append(Vector2(0,20))
	check(build.try_build(Vector2(0,20), stats) == null, "不同塔位占地重叠拒绝")
	check(build.placement_result.reason == &"overlap" and charges == 1, "重叠拒绝不扣费")
	track.slots.append(Vector2(0,30))
	check(build.try_build(Vector2(0,30), stats) != null, "相邻整格仅边缘接触可建造")
	check(charges == 2, "相邻塔位扣费一次")
	track.blocked_cells.append(Vector2(360,0))
	check(build.try_build(Vector2(360,0), stats) == null, "禁建格拒绝")
	check(build.placement_result.reason == &"blocked" and charges == 2, "禁建原因与扣费顺序")
	build.remove_tower(tower)
	tower.queue_free()
	check(build.try_build(point, stats) != null, "塔位释放后可复用")
	check(charges == 3, "复用仅扣一次")
	check(reports == 7, "每次外层操作均发结果变更")
	build.debit = func(_stats): return false
	check(build.try_build(Vector2(360,60), stats) == null, "P2拒绝扣费则不建塔")
	check(build.placement_result.reason == &"payment_rejected", "保留扣费失败原因")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_G
	battle._unhandled_key_input(key)
	check(battle.placement_mode, "第二关G键打开点击放置验收")
	battle._unhandled_key_input(key)
	check(not battle.placement_mode, "再次G键退出")
	print("P1_PLACEMENT_RESULT checks=%d failures=%d" % [checks,failures])
	quit(0 if failures == 0 else 1)
