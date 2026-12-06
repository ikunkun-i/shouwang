extends SceneTree
var failures := 0
var checks := 0
func check(ok: bool,label: String) -> void:
	checks += 1
	if not ok: failures += 1; push_error(label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	for kind in ["A","B","C","N","Boss"]:
		check(CombatArt.enemy_frame(kind,0).get_image().get_pixel(0,0).a<0.1,"transparent background "+kind)
		for i in range(12):
			var tex := CombatArt.enemy_frame(kind,i)
			check(tex!=null and tex.get_image().get_used_rect().has_area(),"nonempty %s frame %d" % [kind,i])
	var field := Node2D.new()
	field.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(field)
	var track := BattleTrack.new()
	track.routes = [PackedVector2Array([Vector2.ZERO,Vector2(300,0)])]
	field.add_child(track)
	var enemy := BattleEnemy.new()
	enemy.configure(EnemyData.make("A"),0,track)
	field.add_child(enemy)
	check(CombatArt.frame_for(enemy)==0,"idle")
	enemy._physics_process(0.5)
	check(CombatArt.frame_for(enemy) in [2,3,4,5],"walk")
	var tower := BattleTower.new()
	tower.configure(TowerData.make("B"),Vector2.RIGHT)
	tower.position = enemy.position+Vector2(20,0)
	field.add_child(tower)
	enemy.target = tower
	enemy.tower_source = func(): return [tower]
	enemy.cooldown = 0.1
	check(CombatArt.frame_for(enemy)==6,"windup")
	enemy._physics_process(0.11)
	check(CombatArt.frame_for(enemy)==7 and tower.hit_flash>0,"attack and tower hit")
	enemy.take_damage(1)
	check(CombatArt.frame_for(enemy)==9,"hit priority")
	enemy.apply_freeze(1)
	var time := enemy.art_time
	enemy._physics_process(0.5)
	check(enemy.art_time==time and not enemy.art_moving,"freeze stops walk")
	var kills := [0]
	enemy.on_killed = func(_e): kills[0]+=1
	enemy.take_damage(10000)
	enemy.take_damage(10000)
	check(enemy.dead and kills[0]==1,"death reward exactly once")
	tower.take_damage(100000)
	check(tower.dead,"tower death immediate")
	var ghosts := get_nodes_in_group("combat_remains")
	check(ghosts.size()==2,"enemy and tower detached deaths")
	await process_frame
	check(not is_instance_valid(enemy) and not is_instance_valid(tower),"logical units removed")
	for ghost in ghosts:
		check(is_instance_valid(ghost),"death persists after unit freed")
		ghost._process(1.3)
	await process_frame
	check(get_nodes_in_group("combat_remains").is_empty(),"death visuals expire")
	for path in ["res://scripts/data/test_wave_01.tres","res://scripts/data/test_wave_02.tres","res://scripts/data/test_wave_03.tres","res://scripts/data/level2_wave_01.tres","res://scripts/data/level2_wave_02.tres","res://scripts/data/level2_wave_03.tres"]:
		for entry in load(path).entries: check(entry.kind!="N","no ninja level1/2")
	field.queue_free()
	await process_frame
	print("COMBAT_ANIMATION checks=%d failures=%d" % [checks,failures])
	quit(0 if failures==0 else 1)
