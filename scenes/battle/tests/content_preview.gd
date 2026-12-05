extends Node2D
## P1 配置交接演示，不接正式流程或经济。Inspector 选 0/1/2 关；F1/F2/F3 切换。
@export_range(0, 2) var station_index := 0
@export var with_art := true
var fixture_kind := "A"
var battle: Node2D
func _ready() -> void:
	show_level(station_index)
func show_level(index: int) -> void:
	var content := LevelContent.get_level(index, with_art)
	if content.is_empty(): return
	if is_instance_valid(battle):
		remove_child(battle)
		battle.queue_free()
	station_index = index
	Engine.time_scale = 1.0
	battle = content.preview_scene.instantiate()
	# 显式启用 P2 配置中的点数，普通白模入口仍保留旧生命验收参数。
	for id in range(1, 4):
		(battle.get_node("Battlefield/基地%d" % id) as BattleBase).configure_points(LevelContent.configured_base_points())
	add_child(battle)
func _input(event: InputEvent) -> void:
	# 仅这个 P1 验收入口支持战斗中补放；不走正式卡牌、扣费或 HUD。
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if battle.placement_mode and not battle.director.finished:
			battle.build.place_fixture(battle.battlefield.get_local_mouse_position(), TowerData.make(fixture_kind))
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_1, KEY_2, KEY_3]:
			fixture_kind = ["A", "B", "C"][event.keycode - KEY_1]
			battle.mode = "独立测试补放 %s（不扣费）" % fixture_kind
			battle.queue_redraw()
			get_viewport().set_input_as_handled()
		elif event.keycode in [KEY_F1, KEY_F2, KEY_F3]:
			show_level(event.keycode - KEY_F1)
			get_viewport().set_input_as_handled()
		elif event.keycode in [KEY_R, KEY_F]:
			# 在本演示容器内重建，防止原独立 runner 的 restart 把场景移到容器外。
			show_level(station_index)
			if event.keycode == KEY_F:
				for tower in battle.build.live_towers().duplicate():
					tower.take_damage(tower.health)
				battle.mode = "无防御 · 漏怪失败测试"
			get_viewport().set_input_as_handled()
