extends SceneTree
## 只验证 P1 战斗；交易测试回调只统计次数，不模拟钱包或退款比例。
var checks := 0
var failures := 0
var containers: Array[Node] = []
var charged := 0
var refunded := 0

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("FAIL: " + label)

func board() -> Node2D:
	var parent := Node2D.new()
	root.add_child(parent)
	parent.set_physics_process(false)
	containers.append(parent)
	return parent

func straight(parent: Node) -> BattleTrack:
	var track := BattleTrack.new()
	track.routes = [PackedVector2Array([Vector2(300,0), Vector2.ZERO])]
	track.slots = [Vector2(90,0), Vector2(120,0)]
	parent.add_child(track)
	return track

func tower_at(parent: Node, kind: String, point: Vector2) -> BattleTower:
	var tower := BattleTower.new()
	tower.configure(TowerData.make(kind), Vector2.RIGHT)
	tower.position = point
	parent.add_child(tower)
	tower.set_physics_process(false)
	return tower

func enemy_at(parent: Node, track: BattleTrack, kind: String, point: Vector2) -> BattleEnemy:
	var enemy := BattleEnemy.new()
	enemy.configure(EnemyData.make(kind), 0, track)
	enemy.position = point
	enemy.progress = 300.0 - point.x
	parent.add_child(enemy)
	enemy.set_physics_process(false)
	return enemy

func run() -> void:
	var parent := board()
	var track := straight(parent)
	check(is_equal_approx(track.route_length(0), 300.0), "路线总长")
	check(track.sample(0, 45) == Vector2(255,0), "路径插值")
	check(track.nearest_slot(Vector2(101,0)) == 0, "距离容差内吸附")
	check(track.nearest_slot(Vector2(90,13)) == -1, "距离容差外拒绝")
	check(track.choose_facing(Vector2(90,0)) == Vector2.RIGHT, "迎着来敌朝右")
	check(track.choose_facing(Vector2(90,60)) == Vector2.ZERO, "没有重合路线不猜朝向")
	track.routes.append(PackedVector2Array([Vector2(90,-180), Vector2(90,0)]))
	check(track.choose_facing(Vector2(90,0)) == Vector2.RIGHT, "多个方向选最长反向路段")
	track.routes[1] = PackedVector2Array([Vector2(90,-270), Vector2(90,0)])
	check(track.choose_facing(Vector2(90,0)) == Vector2.UP, "更长方向覆盖原选择")
	track.routes.resize(1)

	var a := tower_at(parent,"A",Vector2(90,0))
	var c := tower_at(parent,"C",Vector2(90,0))
	var b := tower_at(parent,"B",Vector2(90,0))
	check(a.in_range(Vector2(300,15)), "A射线整格宽边界")
	check(not a.in_range(Vector2(300,15.01)), "A射线宽度外")
	check(not a.in_range(Vector2(60,0)), "A不打后方")
	check(c.in_range(Vector2(135,45)), "C方阵角点")
	check(not c.in_range(Vector2(135.01,0)), "C方阵外")
	var e1 := enemy_at(parent,track,"A",Vector2(130,0))
	var e2 := enemy_at(parent,track,"A",Vector2(160,0))
	var hidden := enemy_at(parent,track,"C",Vector2(110,0))
	var candidates: Array[BattleEnemy] = [e2,hidden,e1]
	a.enemy_source = func() -> Array[BattleEnemy]: return candidates
	a.select_target()
	check(a.target == e1, "忽略隐身，锁定剩余路程最短者")
	var prior := e1.health
	a._physics_process(0.5)
	check(e1.health == prior, "攻击间隔未满不造成伤害")
	a._physics_process(0.5)
	check(e1.health == prior-100, "满1秒造成100伤害")
	b.enemy_source = a.enemy_source
	b._physics_process(100)
	check(e1.health == prior-100, "B不主动攻击")
	c.enemy_source = func() -> Array[BattleEnemy]: return [hidden]
	c.select_target()
	c.attack_target()
	check(hidden.health == 700, "只有隐身不触发C")
	c.enemy_source = func() -> Array[BattleEnemy]: return [hidden,e1,e2]
	c.select_target()
	c.attack_target()
	check(hidden.health == 350, "C范围波及隐身")
	check(e1.health == 250, "C主目标只受350无额外1点")
	check(e2.health == 700, "范围外不受伤")

	var stopped := enemy_at(parent,track,"A",Vector2(160,0))
	stopped.tower_source = func() -> Array[BattleTower]: return [b]
	stopped.move_along_route(100)
	check(is_equal_approx(stopped.position.x,117.5) and stopped.blocked, "大步进准确停在25单位共边处")
	var stopped2 := enemy_at(parent,track,"A",Vector2(160,0))
	stopped2.tower_source = stopped.tower_source
	stopped2.move_along_route(100)
	check(stopped2.position == stopped.position, "阻挡数量无限制")
	var bypass := enemy_at(parent,track,"C",Vector2(160,0))
	bypass.tower_source = stopped.tower_source
	bypass.move_along_route(100)
	check(is_equal_approx(bypass.position.x,60), "隐身穿越阻挡")
	var offset := enemy_at(parent,track,"A",Vector2(160,0))
	var side_tower := tower_at(parent,"B",Vector2(90,3))
	offset.tower_source = func() -> Array[BattleTower]: return [side_tower]
	offset.move_along_route(100)
	check(is_equal_approx(offset.position.x,60), "共边不足25不阻挡")
	var fast := enemy_at(parent,track,"A",Vector2(300,0))
	var slow := enemy_at(parent,track,"A",Vector2(300,0))
	for tick in range(30): fast._physics_process(1.0/30.0)
	for tick in range(120): slow._physics_process(1.0/120.0)
	check(fast.position.distance_to(slow.position)<0.001 and is_equal_approx(fast.position.x,270), "30与120Hz位移一致")
	var ranged := enemy_at(parent,track,"B",Vector2(180,0))
	check(ranged.can_attack(b), "远程半径90含边界")
	ranged.position.x += 0.01
	check(not ranged.can_attack(b), "远程半径90外拒绝")
	var armor := enemy_at(parent,track,"A",Vector2(200,0))
	armor.data.armor=20
	armor.take_damage(100)
	check(armor.health==620, "测试护甲减伤")
	armor.take_damage(100,true)
	check(armor.health==520, "特殊伤害绕过测试护甲")

	var build := BuildSystem.new()
	parent.add_child(build)
	build.track=track
	build.tower_parent=parent
	build.events=CombatEvents.new()
	check(build.try_build(Vector2(90,0),TowerData.make("A"))==null, "缺少P2接口拒绝购买")
	build.debit=func(_stats: TowerData) -> bool:
		charged+=1
		return true
	check(build.try_build(Vector2(999,999),TowerData.make("A"))==null and charged==0, "非法位置不扣费")
	var built:=build.try_build(Vector2(90,0),TowerData.make("A"))
	check(built!=null and charged==1, "合法位置只调用一次扣费")
	built.set_physics_process(false)
	check(build.try_build(Vector2(90,0),TowerData.make("A"))==null and charged==1, "占用塔位不扣费")
	check(not build.try_sell(built), "缺少退款接口不拆塔")
	build.refund=func(_tower: BattleTower) -> bool:
		refunded+=1
		return true
	check(build.try_sell(built) and refunded==1 and track.is_available(0), "退款成功才释放塔位")
	var reused:=build.place_fixture(Vector2(90,0),TowerData.make("B"))
	reused.set_physics_process(false)
	check(reused!=null, "塔位可复用")
	track.release(0,built)
	check(not track.is_available(0), "旧塔不能释放新塔位")
	reused.take_damage(9999)
	check(track.is_available(0), "塔被摧毁释放位置")
	build.debit=func(_stats: TowerData) -> bool: return false
	check(build.try_build(Vector2(90,0),TowerData.make("A"))==null and track.is_available(0), "扣费失败不占塔位")

	var event_stream:=CombatEvents.new()
	var base:=BattleBase.new()
	base.events=event_stream
	parent.add_child(base)
	for i in range(5): base.receive_leak()
	check(base.health==0 and event_stream.history.size()==1, "基地生命不为负且失守只发一次")
	var wave:=WaveData.new()
	wave.entries=[{"kind":"A","route":0,"count":3,"start":1.0,"interval":2.0}]
	check(wave.schedule().size()==3 and wave.schedule()[2].time==5.0, "波次表展开时间")
	var director:=WaveDirector.new()
	parent.add_child(director)
	director.set_physics_process(false)
	director.events=event_stream
	director.track=track
	director.enemy_parent=parent
	director.bases=[base]
	var spawned:=director.spawn_enemy("A",0)
	spawned.set_physics_process(false)
	spawned.take_damage(9999)
	spawned.take_damage(9999)
	check(director.killed==1 and director.enemies.is_empty(), "敌人重复受击不重复计杀")
	director.finish(true)
	director.finish(false)
	check(event_stream.history[-1].event==&"station_cleared", "终局只发布一次")
	var turn_track:=BattleTrack.new()
	turn_track.routes=[PackedVector2Array([Vector2(60,0),Vector2(60,60),Vector2.ZERO+Vector2(0,60)])]
	parent.add_child(turn_track)
	var turning:=BattleEnemy.new()
	turning.configure(EnemyData.make("A"),0,turn_track)
	parent.add_child(turning)
	turning.set_physics_process(false)
	turning.move_along_route(90)
	check(turning.position==Vector2(30,60), "单帧跨拐角不切弯")
	for node in containers:
		node.queue_free()
	await process_frame
	print("P1_TEST_RESULT checks=%d failures=%d" % [checks,failures])
	quit(1 if failures else 0)
