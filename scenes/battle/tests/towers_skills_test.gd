extends SceneTree
var checks := 0
var failed := 0
func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failed += 1
		push_error(label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	for kind in ["a","b","c","d"]:
		var texture: Texture2D = load("res://scenes/battle/tower/art/tower_%s.png" % kind)
		check(texture.get_image().detect_alpha()!=Image.ALPHA_NONE,"塔"+kind+"透明通道")
	var track := BattleTrack.new()
	track.routes = [PackedVector2Array([Vector2(0,0),Vector2(300,0)])]
	track.grid_bounds = Rect2(-90,-150,480,300)
	track.slots = [Vector2(120,0),Vector2(120,30)]
	root.add_child(track)
	var field := Node2D.new()
	root.add_child(field)
	var build := BuildSystem.new()
	build.track = track
	build.tower_parent = field
	var enemies: Array[BattleEnemy] = []
	build.enemy_source = func(): return enemies
	root.add_child(build)
	var trench := build.place_fixture(Vector2(90,0),TowerData.make("D"))
	check(trench != null,"D放路上")
	trench.set_physics_process(false)
	check(build.placement_reason(Vector2(120,30),TowerData.make("D"))==&"road_required","D不能放台上")
	for kind in ["A","B","C","Boss"]:
		var enemy: BattleEnemy
		if kind=="Boss":
			enemy = PirateBoss.new()
			enemy.setup(track,BossData.new(),42)
		else:
			enemy = BattleEnemy.new()
			enemy.configure(EnemyData.make(kind),0,track)
		enemy.tower_source = build.live_towers
		field.add_child(enemy)
		enemy.set_physics_process(false)
		enemies.append(enemy)
		enemy.move_along_route(250)
		check(enemy.blocked and is_equal_approx(enemy.progress,62.5),kind+"大步进不能穿过D")
	var stealth := enemies[2]
	trench.select_target()
	var previous := stealth.health
	trench._physics_process(1.49)
	check(stealth.health==previous,"沟壕不提前攻击")
	trench._physics_process(0.02)
	check(stealth.health==previous-150,"沟壕按间隔群伤含隐身")
	var skills := BattleSkills.new()
	skills.build = build
	skills.enemy_source = func(): return enemies
	root.add_child(skills)
	skills.set_physics_process(false)
	check(skills.cast(&"skill_solidify",Vector2(60,0))==&"","凝固可施放")
	var boss := enemies[3] as PirateBoss
	var boss_pos := boss.position
	var summon_timer := boss.summon_left
	boss._physics_process(1.0)
	check(boss.position==boss_pos and boss.summon_left==summon_timer,"凝固停止Boss移动和技能")
	boss.overclock_left = 8
	boss.apply_freeze(3)
	check(boss.frozen_left==3,"手稿凝固包括超频Boss")
	track.slots.append(Vector2(330,0))
	var attack := build.place_fixture(Vector2(330,0),TowerData.make("A"))
	attack.set_physics_process(false)
	check(skills.cast(&"skill_heat",Vector2(300,30))==&"","散热")
	check(is_equal_approx(attack.data.attack_interval,1.0/1.5),"散热1.5攻速")
	attack._physics_process(8.1)
	check(is_equal_approx(attack.data.attack_interval,1.0),"散热到期还原")
	var old_health := stealth.health
	check(skills.cast(&"skill_corrosion",Vector2(60,0))==&"","锈蚀")
	skills._physics_process(1.0)
	check(stealth.health==old_health-75 and stealth.slow_factor==0.6,"毒跳与减速")
	check(skills.cast(&"skill_expand",Vector2(180,0))==&"invalid_terrain","开辟不能覆盖道路")
	var old_count := track.slots.size()
	check(skills.cast(&"skill_expand",Vector2(180,-120))==&"","开辟合法空地")
	check(track.slots.size()==old_count+4,"开辟精确四格")
	check(build.place_fixture(Vector2(180,-120),TowerData.make("B"))==null,"盾塔不可放开辟空地")
	check(build.place_fixture(Vector2(180,-120),TowerData.make("C"))!=null,"新地块可建力场高塔")
	check(build.place_fixture(Vector2(210,0),TowerData.make("B"))!=null,"盾塔可在道路新增一格塔位")
	check(build.placement_reason(Vector2(0,0),TowerData.make("B"))==&"road_required","盾塔不占出生点")
	var hp := boss.health
	check(skills.cast(&"skill_purify",Vector2(60,0))==&"","净化十字")
	check(boss.health==hp-1000,"净化伤害Boss")
	var state := root.get_node("GameState")
	state.reset_run()
	state.fee = 500
	state.add_card(&"tower_B")
	track.slots.append(Vector2(240,0))
	var bridge: RefCounted = load("res://scripts/economy/build_economy_bridge.gd").attach(build)
	var free_tower := build.try_build(Vector2(240,0),TowerData.make("B"),&"tower_B")
	check(free_tower != null and state.fee==500 and not state.has_card(&"tower_B"),"P2塔牌消耗且不扣费")
	check(build.try_sell(free_tower) and state.fee==500,"免费塔拆除不退款")
	attack.health = 500
	state.set_upgrade(&"tower",1)
	check(is_equal_approx(attack.data.attack,110) and is_equal_approx(attack.health,550),"一档攻击与生命比例刷新")
	check(is_equal_approx(attack.data.attack_interval,1.0/1.1),"一档攻击间隔")
	state.set_upgrade(&"tower",2)
	check(is_equal_approx(attack.data.attack,130) and is_equal_approx(attack.data.max_health,1300),"二档覆盖不叠乘")
	track.slots.append(Vector2(360,0))
	var upgraded := build.place_fixture(Vector2(360,0),TowerData.make("A"))
	check(is_equal_approx(upgraded.data.attack,130),"新建塔读取现有强化")
	state.reset_run()
	check(bridge != null,"经济适配器保活")
	print("TOWERS_SKILLS: %d checks, %d failures" % [checks,failed])
	# 经济音效触发后显式停止播放，避免headless极速退出留下播放资源。
	for tower in build.live_towers(): tower.set_physics_process(false)
	stop_audio(root)
	await create_timer(0.2).timeout
	field.queue_free()
	track.queue_free()
	build.queue_free()
	skills.queue_free()
	await process_frame
	quit(1 if failed else 0)

func stop_audio(node: Node) -> void:
	if node is AudioStreamPlayer: node.stop()
	for child in node.get_children(): stop_audio(child)
