class_name LevelContent
extends RefCounted
## P1 三关内容接口。station_index 与 GameState 一致，从 0 开始；不推进流程。
## 原白模、美术版、点数验收入口并存，P3 可按下面的显式配置接线。
static func get_level(station_index: int, art: bool = false) -> Dictionary:
	if station_index == 3:
		return boss_level()
	if station_index < 0 or station_index > 2:
		return {} # 尚未制作的关卡不悄悄回退到第一关。
	var number := station_index + 1
	var white := "res://scenes/battle/battle.tscn" if number == 1 else "res://scenes/battle/battle_level_%d.tscn" % number
	var scene := "res://scenes/battle/battle_level_%d_art.tscn" % number if art else white
	var packed := load(scene) as PackedScene
	var template := packed.instantiate() as Node2D
	var field := template.get_node("Battlefield") as Node2D
	var positions: Array[Vector2] = []
	for id in range(1, 4):
		positions.append((field.get_node("基地%d" % id) as Node2D).position)
	var waves: Array[WaveData] = template.get("wave_resources").duplicate()
	var result := {"station_index": station_index, "label": "I-1-%d" % number,
		"preview_scene": packed, "track_scene": load("res://scenes/battle/track/level_i_1_%d%s.tscn" % [number, "_art" if art else ""]),
		"battlefield_transform": field.transform, "base_positions": positions,
		"art_version": "complete-art-animation-2026-12-06" if art else "whitebox",
		"presentation_script": load("res://scenes/battle/track/latest_map_view.gd") if art else null,
		"waves": waves, "paths": path_mapping(station_index)}
	template.free()
	return result

## path_id 表示目标基地航路；分支用 route_variant 单独标明，不增加基地数。
static func path_mapping(station_index: int) -> Dictionary:
	if station_index == 3: return {"path_1": 0}
	if station_index < 0 or station_index > 2:
		return {}
	return {"path_1": 0, "path_2": 1, "path_3": 2}

## 只读 P2 配置。三关地图均为三个基地；经济表站点数不一致须由 P2 调整。
static func configured_base_points() -> int:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	if parsed is Dictionary:
		return int(parsed.get("base_points_per_base", 0))
	return 0

## 第四关使用独立Boss控制器和显示投影，不能当作普通WaveDirector装配。
## P3可使用preview_scene独立入口，或按director_script和boss_config接线；不推进流程。
static func boss_level() -> Dictionary:
	return {"station_index":3, "art_version":"complete-art-animation-2026-12-06", "label":"I-1-4 / Boss 完整关卡美术动作版",
		"preview_scene":load("res://scenes/battle/battle_level_4.tscn"),
		"track_scene":load("res://scenes/battle/track/level_i_1_4.tscn"),
		"director_script":load("res://scenes/battle/enemy/boss_director.gd"),
		"boss_config":load("res://scripts/data/level4_boss.tres"),
		"battlefield_transform":Transform2D.IDENTITY,
		"base_positions":[Vector2(60,120)],"paths":{"path_1":0},
		"waves":[],"encounter_type":"boss", "presentation_script":load("res://scenes/battle/track/level4_view.gd")}
