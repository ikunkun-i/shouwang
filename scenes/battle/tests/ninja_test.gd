extends SceneTree
var failures := 0
var checks := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var track := BattleTrack.new()
	track.routes = [PackedVector2Array([Vector2.ZERO,Vector2(300,0)])]
	root.add_child(track)
	var field := Node2D.new()
	field.process_mode = Node.PROCESS_MODE_DISABLED
	root.add_child(field)
	var build := BuildSystem.new()
	build.track = track
	build.tower_parent = field
	root.add_child(build)
	var shield := build.place_fixture(Vector2(90,0),TowerData.make("B"))
	var second := build.place_fixture(Vector2(180,0),TowerData.make("D"))
	var ninja := BattleEnemy.new()
	ninja.configure(EnemyData.make("N"),0,track)
	ninja.tower_source = build.live_towers
	field.add_child(ninja)
	ninja._physics_process(1)
	check(not ninja.blink_used and ninja.progress==24,"自由行走不消耗瞬移")
	ninja.apply_freeze(1)
	ninja._physics_process(1)
	check(not ninja.blink_used and ninja.progress==24,"凝固停止忍者")
	ninja.move_along_route(100)
	check(ninja.blocked and ninja.progress==62.5,"先真实接触道路盾塔")
	check(ninja.try_blink() and ninja.progress>117.5 and ninja.progress<119,"只越过一个塔身")
	check(not ninja.can_attack(shield),"落地后不回头攻击刚越过的盾塔")
	var landed := ninja.progress
	ninja._physics_process(0.1)
	check(ninja.progress>landed,"瞬移后继续前进")
	ninja.move_along_route(100)
	check(ninja.blocked and is_equal_approx(ninja.progress,152.5),"第二座塔仍阻挡")
	check(not ninja.try_blink(),"一生只有一次瞬移")
	# 落点紧邻第二座塔时，不能把两座塔一并跨过。
	second.position = Vector2(120,0)
	ninja.progress = 62.5
	ninja.position = Vector2(62.5,0)
	ninja.blink_used = false
	ninja.blocking_tower = shield
	check(not ninja.try_blink() and not ninja.blink_used and ninja.progress==62.5,"落点重叠拒绝且不耗次数")
	second.position = Vector2(180,0)
	track.routes = [PackedVector2Array([Vector2.ZERO,Vector2(90,0),Vector2(90,150)])]
	check(ninja.try_blink() and ninja.position.x==90 and ninja.position.y>27.5,"弯道按弧长落点，不斜切路径")
	check(ninja.route_id==0 and ninja.route_variant==&"","瞬移不更换航路")
	# 独立范围脉冲必须能处理唯一一个隐身敌人。
	track.slots.append(Vector2(30,30))
	var pulse := build.place_fixture(Vector2(30,30),TowerData.make("C"))
	var stealth := BattleEnemy.new()
	stealth.configure(EnemyData.make("C"),0,track)
	stealth.position = Vector2(30,0)
	field.add_child(stealth)
	pulse.enemy_source = func(): return [stealth] if not stealth.dead else []
	check(not pulse.can_target(stealth),"隐身仍不能被普通索敌")
	pulse._physics_process(2.9)
	check(stealth.health==420,"力场不能提前跳伤害")
	pulse._physics_process(0.11)
	check(stealth.health==70,"没有可见目标也周期命中隐身")
	pulse._physics_process(3)
	check(stealth.dead,"孤立隐身可以清场")
	print("NINJA checks=%d failures=%d" % [checks,failures])
	quit(1 if failures else 0)
