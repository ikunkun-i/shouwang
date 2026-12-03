extends SceneTree
## 实际窗口坐标 -> 战场局部坐标 -> 建造判定，覆盖缩放后的第二关鼠标点击。
var failures := 0
func _initialize() -> void:
	call_deferred("run")
func click(battle: Node2D, point: Vector2) -> void:
	Input.warp_mouse(battle.battlefield.to_global(point))
	await process_frame
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	battle._unhandled_input(event)
func verify(value: bool, label: String) -> void:
	if not value:
		failures += 1
		push_error(label)
func run() -> void:
	var battle = load("res://scenes/battle/battle_level_2.tscn").instantiate()
	battle.use_defenses = false
	root.add_child(battle)
	current_scene = battle
	await process_frame
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_G
	battle._unhandled_key_input(key)
	await click(battle, Vector2(0,0))
	verify(battle.build.towers.size() == 1, "点击空塔位出现白模")
	await click(battle, Vector2(0,0))
	verify(battle.build.towers.size() == 1 and battle.build.placement_result.reason == &"occupied", "已占用位不重复建塔")
	battle.track.slots.append(Vector2(0,20))
	await click(battle, Vector2(0,20))
	verify(battle.build.towers.size() == 1 and battle.build.placement_result.reason == &"overlap", "重叠位不建塔")
	await click(battle, Vector2(-100,0))
	verify(battle.build.towers.size() == 1 and battle.build.placement_result.reason == &"outside_slot", "非法区域不建塔")
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("/tmp/shouwang-level2-placement.png")
	print("P1_CLICK_RESULT checks=4 failures=%d" % failures)
	quit(0 if failures == 0 else 1)
