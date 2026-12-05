extends SceneTree
var failures := 0
func _initialize() -> void:
	call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
func run() -> void:
	var preview: Node2D = load("res://scenes/battle/tests/content_preview.tscn").instantiate()
	preview.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(preview)
	for number in [1, 2, 3]:
		preview.show_level(number - 1)
		await process_frame
		var battle: Node2D = preview.battle
		check(battle.director.bases.size() == 3 and battle.director.bases[0].health == 3, "配置装配三基地点数")
		check(battle.director.waves.size() == (3 if number == 1 else 4), "配置按关号切换波次")
		check(battle.director.configuration_errors().is_empty(), "开战配置有效")
		for defenses in [true, false]:
			if not defenses:
				var event := InputEventKey.new()
				event.keycode = KEY_F
				event.pressed = true
				preview._input(event)
				await process_frame
				battle = preview.battle
			battle.director.start()
			var steps := 0
			var reinforced := false
			while not battle.director.finished and steps < 36000:
				# 第二关三点模式需要在末波前补防御；模拟玩家合法重新部署，不改属性或波次。
				# 此处仅验收空间与战斗，不声称验证正式经济是否足够购买。
				if defenses and number == 2 and battle.director.wave_index == 3 and not reinforced:
					reinforced = true
					for spec: Dictionary in battle.track.fixture_specs():
						if battle.build.placement_reason(spec.point, TowerData.make(spec.kind)) == &"":
							battle.build.place_fixture(spec.point, TowerData.make(spec.kind))
				for tower in battle.build.live_towers().duplicate(): tower._physics_process(1.0 / 60)
				for enemy in battle.director.live_enemies().duplicate():
					if not battle.director.finished: enemy._physics_process(1.0 / 60)
				battle.director._physics_process(1.0 / 60)
				steps += 1
				if steps % 60 == 0: await process_frame
			check(battle.result == ("胜利" if defenses else "失败"), "三关点数模式有防御胜利、无防御失败")
			print("POINTS_SCENARIO level=%d defenses=%s result=%s" % [number, defenses, battle.result])
	preview.queue_free()
	await process_frame
	print("CONTENT_PREVIEW failures=%d" % failures)
	quit(0 if failures == 0 else 1)
