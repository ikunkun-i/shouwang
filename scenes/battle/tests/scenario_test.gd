extends SceneTree
## 加载真正的 battle.tscn，用固定步长验证完整三波和无防御失败。
var failed := false

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	for defenses in [true, false]:
		var battle: Node2D = load("res://scenes/battle/battle.tscn").instantiate()
		battle.use_defenses = defenses
		battle.process_mode = Node.PROCESS_MODE_DISABLED
		root.add_child(battle)
		var director: WaveDirector = battle.director
		var build: BuildSystem = battle.build
		var valid: bool = battle.track.routes.size() == 3 and director.bases.size() == 3
		for index in range(3):
			var route: PackedVector2Array = battle.track.routes[index]
			valid = valid and route[-1] == director.bases[index].position
			for point in range(1,route.size()):
				var offset := route[point] - route[point-1]
				valid = valid and (is_zero_approx(offset.x) or is_zero_approx(offset.y))
		valid = valid and (build.towers.size() == 10 if defenses else build.towers.is_empty())
		director.start()
		var elapsed := 0.0
		while not director.finished and elapsed < 240.0:
			for tower in build.live_towers().duplicate():
				tower._physics_process(1.0/60.0)
			for enemy in director.live_enemies().duplicate():
				if not director.finished:
					enemy._physics_process(1.0/60.0)
			director._physics_process(1.0/60.0)
			elapsed += 1.0/60.0
			if int(elapsed * 60) % 60 == 0:
				await process_frame
		var expected := "胜利" if defenses else "失败"
		valid = valid and battle.result == expected
		var terminals := 0
		for fact: Dictionary in battle.events.history:
			if fact.event in [&"station_cleared", &"station_failed"]:
				terminals += 1
		valid = valid and terminals == 1
		print("P1_SCENARIO defenses=%s result=%s seconds=%.2f killed=%d leaked=%d valid=%s" % [defenses,battle.result,elapsed,director.killed,director.leaked,valid])
		if not valid:
			failed = true
		battle.queue_free()
		await process_frame
	quit(1 if failed else 0)
