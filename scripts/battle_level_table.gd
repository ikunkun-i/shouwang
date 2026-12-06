extends RefCounted
## 关号 → 关卡内容（P3 侧的一层薄转接）。
##
## 为什么这层现在只剩几十行：
##   2026-12-05 P1 交付了 `scripts/data/level_content.gd`（`class_name LevelContent`），
##   三关的地图 PackedScene、battlefield_transform、base_positions、waves、paths
##   全部由 P1 提供，并且明说了「不存在的关卡返回空字典，不用第一关掩盖缺失」。
##   这份数据本来是我在 2026-12-05 早些时候抄进一张表里的（`levels()` 那张 5 行表），
##   现在源头有了，抄本必须删掉——两份数据一定会漂移，而漂移的方式是
##   「P1 改了基地坐标、我的表还是旧的」，症状是塔位能点、塔却建在图上没有的地方。
##
## 这层仍然保留，只做两件 P1 不该管、P3 必须管的事：
##   1. 键名归一。P1 返回 `station_index` / `battlefield_transform` / `base_positions` /
##      `track_scene`；装配器用的是一套更短的名字（`index`/`transform`/`bases`/`track_scene`），
##      在这里转一次，装配器就不用同时记两套 P1 的字段名。
##   2. 越界说明。`GameState.total_stations` 由 P2 的 `data/economy.json` 决定（现在是 5），
##      而 P1 只做了 3 关。多出来的两站必须报清楚「第 4 站没有图」，
##      而不是悄悄让玩家再打一遍第 3 关还以为是自己记错了。

## P1 的关卡内容源。用路径 preload 而不是直接写 `LevelContent.get_level()`：
## 后者依赖 class_name 全局缓存，缓存没重建时会变成解析错误、整个文件都加载不了；
## 路径 preload 只依赖文件在不在，缺了是运行期报错，其余功能照常。
const LEVEL_CONTENT := preload("res://scripts/data/level_content.gd")

## 探测上限。P2 现在配 3 个 station，Boss 关预留到第 4 站；留 8 是为了将来加关不必改这里。
const MAX_PROBE_STATIONS := 8

## ready_count() 的缓存。-1 表示还没探测过。
## 用 static var 而不是 const：探一次要问八九次文件系统，每关装配都问一遍没必要。
static var _ready_stations_cache: int = -1


## P1 第 N 站用的场景在不在。**照抄 `scripts/data/level_content.gd` 的路径规则**：
## 第 1 站是 `battle.tscn`（不是 `battle_level_1.tscn`），之后才有编号版。
## 这里问的是「文件在不在」而不是「get_level 返回什么」——
## 后者会把场景 instantiate 再 free 一遍，只为了知道有没有，代价太大。
static func _scene_exists(station_index: int) -> bool:
	var number := station_index + 1
	var path := "res://scenes/battle/battle.tscn" if number == 1 \
			else "res://scenes/battle/battle_level_%d.tscn" % number
	return ResourceLoader.exists(path)


## P1 目前做好的关卡数（0/1/2 → I-1-1 / I-1-2 / I-1-3）。
##
## **不再写死**（2026-12-05 P2 对接单 P0-2 之后改）：P1 补了 I-1-4 的场景文件，
## 这个数自己就变成 4，本文件与装配器都不用再改一行。
## 之前写死 3 的代价是「P1 交了图、P3 忘了改常量」= 新关被静默当成没有。
static func ready_count() -> int:
	if _ready_stations_cache >= 0:
		return _ready_stations_cache
	var count := 0
	while count < MAX_PROBE_STATIONS and _scene_exists(count):
		count += 1
	_ready_stations_cache = count
	return count


## 取某一站的内容。取不到返回空字典（调用方负责退回场景默认，并已经有报错）。
##
## 返回的键（装配器只认这几个，与 P1 的返回字段区分开）：
##   index       关号，0 起
##   label       "I-1-1" 这种人类可读编号
##   track_path  航路场景路径
##   transform   战场节点的 Transform2D（含位移/缩放，P1 每张图都不同）
##   bases       Array[Vector2]，三个基地在战场节点本地坐标下的位置
##   waves       Array[WaveData]，本关全部波次
##   paths       path_id → route 的映射（P1 给，本关与波次表对表用）
static func entry_for(station_index: int, with_art: bool = false) -> Dictionary:
	var content: Dictionary = LEVEL_CONTENT.get_level(station_index, with_art)
	if content.is_empty():
		# P1 的 get_level 对不存在的关卡刻意返回空字典，不拿第一关顶替。
		# 这里补一句「为什么空」，否则界面上只会表现为「第 4 站和第 3 站一模一样」。
		var ready := ready_count()
		push_error("BattleLevelTable: 第 %d 站没有关卡内容。P1 目前只交付了前 %d 站（I-1-1 ~ I-1-%d），而 P2 的 data/economy.json 配了 %d 个 station。要么 P1 补图，要么 P2 把 stations 减到 %d 个。" % [
			station_index + 1, ready, ready,
			GameState.total_stations, ready,
		])
		return {}

	# P1 给的是 PackedScene，装配器要路径：resource_path 就是当初 load 的那个 res:// 路径。
	var packed: PackedScene = content.get("preview_scene")
	var track_scene: PackedScene = content.get("track_scene")
	if track_scene == null or track_scene.resource_path == "":
		push_error("BattleLevelTable: 第 %d 站的 track_scene 为空或没有磁盘路径（P1 可能改了字段名）" % (station_index + 1))
		return {}

	return {
		"index": int(content.get("station_index", station_index)),
		"label": String(content.get("label", "I-1-%d" % (station_index + 1))),
		"track_path": track_scene.resource_path,
		# PackedScene 原样放行：装配器直接 instantiate 它，不必按路径再 load 一次。
		"track_scene": track_scene,
		"transform": content.get("battlefield_transform", Transform2D.IDENTITY),
		"bases": content.get("base_positions", []),
		"waves": content.get("waves", []),
		"paths": content.get("paths", {}),
		# preview_scene 留着给将来的「关卡缩略图」用，现在没人读。
		"preview_scene": packed,
		# ---- 以下三个键只在 Boss 关（encounter_type == "boss"）才有值 ----
		# 为什么必须原样透传：装配器要据此决定「用哪个 director、波次表是不是真的空」。
		# 少透传一个键，Boss 关就会退化成「三条航路的普通关，但一条波都没有」——
		# 那种失败在画面上表现为「按空格什么都不发生」，比报错更难查。
		"encounter_type": String(content.get("encounter_type", "")),
		"director_script": content.get("director_script"),
		"boss_config": content.get("boss_config"),
		# 美术表现层（P1 的 latest_map_view.gd 那一支）。现在没有接，
		# 但键留在这里，将来接的时候装配器不用再回来改这张表。
		"presentation_script": content.get("presentation_script"),
	}
