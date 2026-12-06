extends SceneTree
const PLANS = preload("res://scenes/battle/tests/economy_clear_test.gd").PLANS
var failures := 0
var checks := 0
var visual := false
func _initialize() -> void: call_deferred("run")
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("RELEASE_CHECK " + label)
func settle() -> void:
	for i in range(5): await process_frame
func run() -> void:
	seed(7)
	visual = "--visual" in OS.get_cmdline_user_args()
	var flow = root.get_node("Flow")
	var state = root.get_node("GameState")
	var fee = root.get_node("Fee")
	flow.start_new_run()
	await settle()
	check(flow.current == flow.Screen.DECK_SELECT,"deck screen")
	flow.start_run(&"mixed")
	await settle()
	for station in range(4):
		check(flow.current == flow.Screen.BRIEF,"brief %d" % station)
		check(state.station_index == station,"station index")
		flow.confirm_briefing()
		await settle()
		var b = current_scene
		if is_instance_valid(b._guide): b._on_guide_finished(true)
		check(b.with_art and is_instance_valid(b._map_view),"formal artwork")
		check(not b.battlefield.visible,"no duplicate topdown units")
		check(b._is_boss_encounter() == (station == 3),"Boss exclusively level4")
		check((b.director is BossDirector) == (station == 3),"director type")
		check(b.director.bases.size() == (1 if station == 3 else 3),"base count")
		check(is_instance_valid(b.skills),"skill executor")
		check(b.build.debit.is_valid() and b.events.forward_fact.is_valid(),"economic bridges")
		b.process_mode = Node.PROCESS_MODE_DISABLED
		fee._income_timer.stop()
		var plan: Array = PLANS[station].duplicate(true)
		# 第二关优先覆盖两侧入口，以应对连续波次；仍通过正式费用/塔牌接口。
		if station == 1: plan = [["C",-30,60],["C",390,60],["C",150,90],["A",0,-210],["A",360,-210],["C",150,-30]]
		var income := 0.0
		var action := 2.0
		var t := 0.0
		var pictured := false
		b.director.start()
		while t < 600 and not b.director.finished:
			t += 1.0/30
			income += 1.0/30
			if income >= fee._passive_interval:
				income -= fee._passive_interval
				fee._on_income_tick()
			if t >= action:
				action += 2.0
				for spec in plan:
					var point := Vector2(spec[1],spec[2])
					if b.build.placement_reason(point,TowerData.make(spec[0])) != &"": continue
					var card_id: StringName = b._card_bar.card_id_for(StringName(spec[0]))
					if card_id == &"" and state.fee < fee.get_tower_cost(StringName(spec[0])): continue
					var tower = b.build.try_build(point,TowerData.make(spec[0]),card_id)
					if station == 0 and tower != null and state.has_card(&"skill_heat"):
						root.get_node("Cards").request_cell_skill(&"skill_heat",Vector2i(point/30))
						check(not state.has_card(&"skill_heat"),"skill consumed via P2")
						check(not b.skills.visuals.is_empty(),"skill effect applied")
					break
			for tower in b.build.live_towers(): tower._physics_process(1.0/30)
			for enemy in b.director.live_enemies().duplicate():
				if not b.director.finished: enemy._physics_process(1.0/30)
			b.skills._physics_process(1.0/30)
			b.director._physics_process(1.0/30)
			if visual and t > 40 and not pictured:
				pictured = true
				b._skill_bar._refresh()
				b._map_view.queue_redraw()
				await process_frame
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("/tmp/formal-level%d.png" % (station+1))
			if int(t*30)%150 == 0 and not b.director.finished: await process_frame
		check(b.director.finished,"battle completed")
		if station != 1: check(t <= (110.0 if station == 0 else 180.0),"compressed pacing target")
		print("FORMAL_STATION ",station+1," seconds=",t," kills=",b.director.killed," leaks=",b.director.leaked)
		await settle()
		check(flow.current == flow.Screen.RESULT and flow.last_result_clear,"real victory result")
		check(flow.last_result_final == (station == 3),"final only level4")
		if station < 3:
			seed(101) # 固定商店样例，不受之前战斗音效随机选择干扰
			flow.continue_from_result(true)
			await settle()
			check(flow.current == flow.Screen.SHOP,"shop")
			# 正常使用关间商店：购买本轮陈列的力场塔/战塔免费券，费用由 P2 判定。
			var shop = root.get_node("Shop")
			for card_id in [&"tower_C", &"tower_A"]:
				for offer in shop.get_offers():
					if offer.card_id == card_id and state.tokens >= int(offer.price): shop.buy_tower_card(card_id)
			shop.close_shop()
			await settle()
	flow.go_to_main_menu()
	await settle()
	check(flow.current == flow.Screen.MAIN_MENU,"return menu")
	print("FORMAL_RELEASE checks=",checks," failures=",failures)
	root.get_node("Audio").shutdown()
	await create_timer(0.2).timeout
	quit(1 if failures else 0)
