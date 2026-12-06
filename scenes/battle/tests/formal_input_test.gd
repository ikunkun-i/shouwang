extends SceneTree
var failures := 0
var checks := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("INPUT_CHECK "+label)
func settle() -> void:
	for i in range(5): await process_frame
func run() -> void:
	var flow = root.get_node("Flow")
	var state = root.get_node("GameState")
	var fee = root.get_node("Fee")
	flow.start_run(&"tower_focus")
	await settle()
	flow.confirm_briefing()
	await settle()
	var b = current_scene
	if is_instance_valid(b._guide): b._on_guide_finished(true)
	fee._income_timer.stop()
	# Use actual earned passive income to test all four building types.
	for i in range(20): fee._on_income_tick()
	var road := Vector2(240,0)
	var screen: Vector2 = b._map_view.project(road)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = screen
	for kind in [&"A",&"C"]:
		var before: int = state.fee
		b._pending_tower = kind
		b._unhandled_input(click)
		check(b.build.live_towers().is_empty() and state.fee == before,"reject road " + kind)
	b._pending_tower = &"B"
	b._pending_card = &"tower_B"
	var before: int = state.fee
	b._unhandled_input(click)
	check(b.build.live_towers().size()==1,"new road cell B through formal click")
	check(state.fee == before and not state.has_card(&"tower_B"),"free tower card once")
	b._pending_tower = &"D"
	b._pending_card = &""
	click.position = b._map_view.project(Vector2(300,0))
	b._unhandled_input(click)
	check(b.build.live_towers().size()==2,"D road click")
	check(state.fee == before-fee.get_tower_cost(&"D"),"D actual price")
	b._pending_tower = &"A"
	click.position = b._map_view.project(Vector2(120,-90),12)
	b._unhandled_input(click)
	check(b.build.live_towers().size()==3,"raised platform click A")
	flow._pause_panel.open()
	check(paused,"pause")
	flow._pause_panel.close()
	check(not paused,"resume")
	b.director.finish(false)
	await settle()
	check(flow.current==flow.Screen.RESULT and not flow.last_result_clear,"failure result")
	flow.restart_run()
	await settle()
	check(flow.current==flow.Screen.DECK_SELECT,"failure restart")
	flow.start_run(&"skill_focus")
	await settle()
	flow.confirm_briefing()
	await settle()
	b = current_scene
	if is_instance_valid(b._guide): b._on_guide_finished(true)
	check(b._skill_bar.column.get_child_count()==4,"three skill hand buttons")
	b._skill_bar._select(&"skill_corrosion")
	click.position = b._map_view.project(Vector2(240,0))
	b._skill_bar._unhandled_input(click)
	check(not state.has_card(&"skill_corrosion") and b.skills.active.size()==1,"skill UI to P2 to P1")
	b._skill_bar._select(&"skill_heat")
	b._skill_bar._unhandled_input(click)
	check(state.has_card(&"skill_heat"),"invalid skill refunded")
	flow.go_to_main_menu()
	await settle()
	print("FORMAL_INPUT checks=",checks," failures=",failures)
	root.get_node("Audio").shutdown()
	await create_timer(0.2).timeout
	quit(1 if failures else 0)
