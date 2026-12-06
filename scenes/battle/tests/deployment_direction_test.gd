extends SceneTree
var checks := 0
var failures := 0
var charges := 0
func check(ok: bool,label: String) -> void:
	checks += 1
	if not ok: failures += 1; push_error(label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	for number in range(1,5):
		var path := "res://scenes/battle/battle_level_%d_art.tscn" % number if number<4 else "res://scenes/battle/battle_level_4.tscn"
		var b: Node2D = load(path).instantiate()
		b.process_mode = Node.PROCESS_MODE_DISABLED
		root.add_child(b)
		for tower in b.build.live_towers():
			check(b.track.on_road(tower.position)==(tower.data.kind in ["B","D"]),"all fixtures obey terrain level %d" % number)
		b.build.debit = func(_data): charges+=1; return true
		for route in b.track.all_route_points():
			for i in range(1,route.size()):
				var center: Vector2 = ((route[i-1]+route[i])*0.5).snapped(Vector2.ONE*30)
				# Even manually-authored road slots must not bypass terrain validation.
				if not b.track.slots.has(center): b.track.slots.append(center)
				for kind in ["A","C"]:
					check(b.build.try_build(center,TowerData.make(kind))==null,"road purchase rejected "+kind)
					check(b.build.place_fixture(center,TowerData.make(kind))==null,"road fixture rejected "+kind)
		for p: Vector2 in b.track.slots.duplicate():
			if b.track.on_road(p): continue
			for kind in ["B","D"]:
				check(b.build.try_build(p,TowerData.make(kind))==null,"road-only towers reject platform "+kind)
		b.queue_free()
		await process_frame
	check(charges==0,"invalid terrain never charges economy")
	var track := BattleTrack.new()
	track.routes = [PackedVector2Array([Vector2.ZERO,Vector2(90,0),Vector2(90,60),Vector2(0,60)])]
	root.add_child(track)
	for kind in ["A","B","C","N","Boss"]:
		var enemy: BattleEnemy
		if kind=="Boss":
			enemy = PirateBoss.new()
			enemy.setup(track,BossData.new(),42)
			enemy.phase = 2
		else:
			enemy = BattleEnemy.new()
			enemy.configure(EnemyData.make(kind),0,track)
		enemy.set_physics_process(false)
		root.add_child(enemy)
		enemy.move_along_route(30)
		check(not enemy.art_left,kind+" right-facing walk")
		enemy.move_along_route(90)
		check(not enemy.art_left,kind+" vertical preserves facing")
		enemy.move_along_route(60)
		check(enemy.art_left,kind+" left-facing after corner")
		enemy.art_attack=0.3
		check(CombatArt.frame_for(enemy)==7 and enemy.art_left,kind+" left attack keeps mirrored atlas")
		enemy.take_damage(100000)
		var ghost = get_nodes_in_group("combat_remains").back()
		check(ghost.left,kind+" death inherits facing")
		enemy.queue_free()
	track.queue_free()
	await process_frame
	print("DEPLOYMENT_DIRECTION checks=%d failures=%d" % [checks,failures])
	quit(1 if failures else 0)
