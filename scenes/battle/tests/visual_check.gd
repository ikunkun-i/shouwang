extends SceneTree
## 用实际GL渲染器保存验收画面；图片只用于本地检查，不是游戏素材。
func _initialize() -> void:
	call_deferred("capture")

func capture() -> void:
	var second := "--level2" in OS.get_cmdline_user_args()
	var scene := "res://scenes/battle/battle_level_2.tscn" if second else "res://scenes/battle/battle.tscn"
	if "--level3" in OS.get_cmdline_user_args():
		scene = "res://scenes/battle/battle_level_3.tscn"
	var prefix := "/tmp/shouwang-level2" if second else "/tmp/shouwang"
	if "--level3" in OS.get_cmdline_user_args(): prefix = "/tmp/shouwang-level3"
	var battle: Node2D = load(scene).instantiate()
	root.add_child(battle)
	current_scene = battle
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(prefix + "-ready.png")
	var start := InputEventKey.new()
	start.keycode = KEY_SPACE
	start.pressed = true
	battle._unhandled_key_input(start)
	await create_timer(4.5).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(prefix + "-combat.png")
	print("P1_VISUAL_CAPTURE_COMPLETE")
	quit()
