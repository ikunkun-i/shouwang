extends SceneTree
## P1 接口回归：三关地图/波次映射、JSON 契约、基地扣点与一次性终局。
var failures := 0
func _initialize() -> void:
	call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
func run() -> void:
	check(LevelContent.get_level(-1).is_empty() and LevelContent.get_level(4).is_empty(), "不存在的关卡不能复用第一关")
	var manifest: Array[Dictionary] = []
	for index in range(3):
		var content := LevelContent.get_level(index)
		var track: BattleTrack = content.track_scene.instantiate()
		root.add_child(track)
		check(content.waves.size() == (3 if index == 0 else 4), "关卡波数正确")
		var documents: Array[Dictionary] = []
		for w in range(content.waves.size()):
			var wave: WaveData = content.waves[w]
			var document := wave.to_document(index + 1, w + 1)
			documents.append(document)
			var parsed := WaveData.parse_document(document, content.paths, track)
			check(parsed.errors.is_empty(), "真实波次必须满足 JSON 契约")
			if parsed.wave != null:
				check(parsed.wave.schedule() == wave.schedule() and parsed.wave.delay_after_wave == wave.delay_after_wave, "导出再读入不能改变数量、时间或分支")
			for spawn in wave.schedule():
				check(track.route_points(spawn.route, spawn.variant)[-1] == content.base_positions[spawn.route], "每条分支终点必须落到指定基地")
		var bad := documents[0].duplicate(true)
		bad.spawns[0].path_id = "missing"
		check(WaveData.parse_document(bad, content.paths, track).wave == null, "拒绝未知路径")
		bad = documents[0].duplicate(true)
		bad.spawns[0].count = 1.5
		check(WaveData.parse_document(bad, content.paths, track).wave == null, "拒绝非整数数量")
		if index == 0:
			# P2 PR #13 已将第一关三波升级成 v2；逐波对齐，而非绑定旧占位数量。
			for wave_index in range(3):
				var current: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/waves/wave_%02d.json" % (wave_index + 1)))
				var parsed := WaveData.parse_document(current, content.paths, track)
				check(parsed.errors.is_empty(), "兼容 P2 v2 波次")
				if parsed.wave != null:
					check(parsed.wave.schedule() == content.waves[wave_index].schedule(), "P2 三波与 P1 投放一致")
			var legacy := {"_schema": "wave/v1", "path_id": "path_2", "spawns": [{"enemy_id": "A", "count": 2, "interval": 1.0}]}
			var legacy_result := WaveData.parse_document(legacy, content.paths, track)
			check(legacy_result.errors.is_empty() and legacy_result.wave.schedule()[0].route == 1, "继续兼容 v1 顶层 path_id")
		manifest.append({"station_index": index, "base_count": content.base_positions.size(), "paths": content.paths, "waves": documents})
		track.queue_free()
		await process_frame
	var delivered: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://scripts/data/three_level_wave_contract.json"))
	check(delivered == JSON.parse_string(JSON.stringify(manifest)), "交接 JSON 必须与当前三关波次一致")
	var sample: Node2D = load("res://scenes/battle/battle.tscn").instantiate()
	sample.use_defenses = false
	sample.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(sample)
	var pulse := WaveData.new()
	pulse.entries = [{"kind":"A","route":0,"count":1,"start":0.0}]
	pulse.delay_after_wave = 0.2
	sample.director.waves.clear()
	sample.director.waves.append(pulse)
	sample.director.waves.append(pulse)
	sample.director.start()
	sample.director._physics_process(0.01)
	sample.director._physics_process(0.21)
	check(sample.director.wave_index == 1 and sample.director.live_enemies().size() == 1, "上一波尚有敌人时也应按投放间隔开始下一波")
	sample.director._physics_process(0.01)
	check(sample.director.live_enemies().size() == 2 and not sample.director.finished, "最终投放完成但未清场不得胜利")
	for enemy in sample.director.live_enemies().duplicate(): enemy.take_damage(100000.0,true)
	sample.director._physics_process(0.01)
	check(sample.director.finished and sample.events.history[-1].event == &"station_cleared", "所有波次敌人清空后正常胜利")
	var invalid := WaveData.new()
	invalid.entries = [{"kind": "A", "route": 99, "count": 1}]
	sample.director.waves.clear()
	sample.director.waves.append(invalid)
	check(not sample.director.configuration_errors().is_empty(), "开战前拒绝没有基地的航路")
	sample.queue_free()
	await process_frame
	var base := BattleBase.new()
	base.name = "基地1"
	base.configure_points(LevelContent.configured_base_points())
	base.events = CombatEvents.new()
	var director := WaveDirector.new()
	director.events = base.events
	director.bases = [base]
	base.on_lost = director.base_destroyed
	root.add_child(base)
	root.add_child(director)
	base.receive_leak()
	check(base.health == 2 and base.events.history.size() == 1 and not director.finished, "第一次漏怪扣一点，不提前失败")
	base.destroy_remaining_points()
	base.destroy_remaining_points()
	base.receive_leak()
	check(base.health == 0 and base.events.history.size() == 3, "摧毁与终局各一次，重复摧毁不扣点")
	check(base.events.history[1].event == &"base_destroyed" and base.events.history[1].facts.points_lost == 2, "摧毁只扣剩余两点")
	check(base.events.history[2].event == &"station_failed", "基地事实必须先于失败事实")
	base.queue_free()
	director.queue_free()
	await process_frame
	# 可重复导出到临时目录；交接文件由验收后的结果保存，不修改 P2 的 data/waves。
	var output := FileAccess.open("/tmp/shouwang-p1-wave-contract.json", FileAccess.WRITE)
	output.store_string(JSON.stringify(manifest, "\t"))
	output.close()
	print("CONTENT_CONTRACT failures=%d" % failures)
	quit(0 if failures == 0 else 1)
