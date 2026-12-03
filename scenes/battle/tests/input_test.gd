extends SceneTree
## 验证测试入口的按键和场景重置，不实现正式流程。
func _initialize() -> void:
	call_deferred("run")

func press(battle: Node, code: Key) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.pressed = true
	battle._unhandled_key_input(key)

func run() -> void:
	var battle: Node = load("res://scenes/battle/battle.tscn").instantiate()
	root.add_child(battle)
	current_scene = battle
	press(battle, KEY_T)
	assert(Engine.time_scale == 4.0)
	press(battle, KEY_T)
	assert(Engine.time_scale == 1.0)
	press(battle, KEY_SPACE)
	assert(battle.director.running)
	press(battle, KEY_SPACE)
	assert(battle.director.wave_index == 0)
	press(battle, KEY_F)
	await process_frame
	battle = current_scene
	assert(battle.build.towers.is_empty() and not battle.director.running)
	press(battle, KEY_R)
	await process_frame
	battle = current_scene
	assert(battle.build.towers.size() == 10 and not battle.director.running)
	print("P1_INPUT_RESULT checks=6 failures=0")
	quit()
