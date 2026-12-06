extends SceneTree
var failures := 0
func _initialize() -> void: call_deferred("run")
func settle() -> void:
	for i in range(5): await process_frame
func check(ok: bool,label: String) -> void:
	print("TRENCH_CHECK ",label,"=",ok)
	if not ok: failures+=1
func run() -> void:
	seed(1)
	var flow=root.get_node("Flow")
	var state=root.get_node("GameState")
	var shop=root.get_node("Shop")
	flow.start_run(&"mixed")
	await settle()
	flow.confirm_briefing()
	await settle()
	check(current_scene._card_bar._cards.has(&"D") and current_scene._card_bar._cards[&"D"].disabled,"unowned D explicitly locked")
	current_scene.director.finish(true)
	await settle()
	flow.continue_from_result(true)
	await settle()
	# Deterministic shop stock; use the real purchase, unlock and next-station APIs.
	for i in range(20):
		if shop.get_offers().any(func(o): return o.card_id == &"tower_D"): break
		shop.open_shop(0)
	print("OFFERS ",shop.get_offers())
	await settle()
	var offer_nodes=current_scene._cards_row.get_children().filter(func(c): return c._id == &"tower_D" and not c.is_queued_for_deletion())
	check(offer_nodes.size()==1,"D shop UI offer")
	if not offer_nodes.is_empty(): offer_nodes[0]._buy_button.pressed.emit()
	check(state.has_card(&"tower_D"),"bought D from shop button")
	check(state.is_tower_unlocked(&"D") and state.has_card(&"tower_D"),"P2 unlock and hand")
	shop.close_shop()
	await settle()
	flow.confirm_briefing()
	await settle()
	var b=current_scene
	if is_instance_valid(b._guide): b._on_guide_finished(true)
	check(state.station_index==1,"entered level2")
	print("UI cards ",b._card_bar._cards.keys()," unlocked ",state.unlocked_towers)
	check(b._card_bar._cards.has(&"D"),"D button exists")
	if b._card_bar._cards.has(&"D"):
		var button: Button=b._card_bar._cards[&"D"]
		check(not button.disabled,"purchased D enabled")
		check(button.is_visible_in_tree() and Rect2(Vector2.ZERO,Vector2(1280,720)).encloses(button.get_global_rect()),"D button inside screen")
		print("D RECT ",button.get_global_rect())
		button.pressed.emit()
		check(b._pending_tower==&"D" and b._pending_card==&"tower_D","UI selects D card")
		var click=InputEventMouseButton.new()
		click.pressed=true
		click.button_index=MOUSE_BUTTON_LEFT
		click.position=b._map_view.project(Vector2(0,0))
		var fee_before:int=state.fee
		b._unhandled_input(click)
		check(b.build.live_towers().any(func(t): return t.data.kind=="D"),"D built on road")
		check(state.fee==fee_before and not state.has_card(&"tower_D"),"one free D consumed")
		check(not button.disabled and state.is_tower_unlocked(&"D"),"D remains unlocked after using voucher")
		await settle()
		if DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("/tmp/shop-trench-level2.png")
	root.get_node("Audio").shutdown()
	await create_timer(0.2).timeout
	print("SHOP_TRENCH failures=",failures)
	quit(1 if failures else 0)
