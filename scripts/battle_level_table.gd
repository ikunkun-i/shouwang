extends RefCounted
## 关卡内容表（P3）。
##
## 为什么要有这张表：
##   正式战斗只有一个场景 `scenes/battle/battle_formal.tscn`，它的航路是 tscn 里
##   写死的 `instance = level_i_1_1.tscn`、三个基地坐标也写死。结果是无论打到第几站，
##   玩家看到的都是同一张图、同样三波——「第 5 站」只是数字变了，地图没变。
##
## 这张表把「第 N 站 = 哪张航路 + 哪组波次 + 基地摆在哪儿 + 战场怎么缩放」写在一处，
## 由 `scripts/battle_runner.gd` 在 `_ready()` 里照着装。装配器本身不改任何 P1 脚本。
##
## 三件事这里不做，别在这里加：
##   1. 不写数值。波次、塔、敌人数值全部引用 P1 已经交的 `scripts/data/*.tres`；
##      这里只写「用哪几个文件」，不写「第几秒出几个什么敌人」。
##   2. 不判断难度曲线、不决定总关数。总关数是 `GameState.total_stations`
##      （P2 从 `data/economy.json` 的 stations 数组读出来的）。
##   3. 不碰经济。基地点数、代币、费用全部在 P2 那边，这里只管「长什么样」。
##
## 第 4、5 站为什么是复用：
##   P1 目前只交付了 I-1-1 / I-1-2 / I-1-3 三张航路，而 P2 的 `data/economy.json`
##   写了 5 个 station。所以第 4、5 站暂时复用第 2、3 站的图，`note` 里写明等补。
##   P1 交了 I-1-4 / I-1-5 之后，只要在下面 levels() 里把那一行的 track / waves
##   换掉即可，装配器一行都不用改。
##
## 波次与航路必须配对，不能随便混：
##   带 `variant` 的波次表引用了**特定航路的分支名**——
##   `level2_wave_*` 用 `lower_right` / `upper_left` / `upper_right`（只在 I-1-2 有），
##   `level3_wave_*` 用 `lower` / `outer` / `right`（只在 I-1-3 有）。
##   张冠李戴会让 `scripts/wave_director.gd` 的 spawn 报
##   「波次引用不存在的航路/分支」，那一波直接空掉。

## 战场节点的变换与三个基地的坐标，全部照抄 P1 对应关卡场景里的写法，
## 不自己调：换缩放会改变格子像素大小，进而影响悬停吸附与高亮框的口径。
const DEFAULT_LABEL := "I-1-1"


## 所有关卡内容，下标即关号（0 起，与 GameState.station_index 一致）。
static func levels() -> Array:
	return [
		{
			"index": 0,
			"label": "I-1-1",
			"name": "月面前哨",
			"track": "res://scenes/battle/track/level_i_1_1.tscn",
			"field_position": Vector2(230, 365),
			"field_scale": 1.7,
			"bases": [Vector2(0, -90), Vector2(0, 0), Vector2(0, 90)],
			"waves": [
				"res://scripts/data/test_wave_01.tres",
				"res://scripts/data/test_wave_02.tres",
				"res://scripts/data/test_wave_03.tres",
			],
			"note": "",
		},
		{
			"index": 1,
			"label": "I-1-2",
			"name": "双线汇合",
			"track": "res://scenes/battle/track/level_i_1_2.tscn",
			"field_position": Vector2(433, 385),
			"field_scale": 1.15,
			"bases": [Vector2(0, -180), Vector2(360, -180), Vector2(180, 30)],
			"waves": [
				"res://scripts/data/level2_wave_01.tres",
				"res://scripts/data/level2_wave_02.tres",
				"res://scripts/data/level2_wave_03.tres",
				"res://scripts/data/level2_wave_04.tres",
			],
			"note": "",
		},
		{
			"index": 2,
			"label": "I-1-3",
			"name": "三面受敌",
			"track": "res://scenes/battle/track/level_i_1_3.tscn",
			"field_position": Vector2(625, 350),
			"field_scale": 0.85,
			"bases": [Vector2(-150, -30), Vector2(120, -180), Vector2(0, 210)],
			"waves": [
				"res://scripts/data/level3_wave_01.tres",
				"res://scripts/data/level3_wave_02.tres",
				"res://scripts/data/level3_wave_03.tres",
				"res://scripts/data/level3_wave_04.tres",
			],
			"note": "",
		},
		{
			"index": 3,
			"label": "I-1-2",
			"name": "双线汇合（复用）",
			"track": "res://scenes/battle/track/level_i_1_2.tscn",
			"field_position": Vector2(433, 385),
			"field_scale": 1.15,
			"bases": [Vector2(0, -180), Vector2(360, -180), Vector2(180, 30)],
			"waves": [
				"res://scripts/data/level2_wave_01.tres",
				"res://scripts/data/level2_wave_02.tres",
				"res://scripts/data/level2_wave_03.tres",
				"res://scripts/data/level2_wave_04.tres",
			],
			"note": "P1 尚未交付 I-1-4，暂复用 I-1-2 的图与波次；补图后只改这一行",
		},
		{
			"index": 4,
			"label": "I-1-3",
			"name": "三面受敌（复用）",
			"track": "res://scenes/battle/track/level_i_1_3.tscn",
			"field_position": Vector2(625, 350),
			"field_scale": 0.85,
			"bases": [Vector2(-150, -30), Vector2(120, -180), Vector2(0, 210)],
			"waves": [
				"res://scripts/data/level3_wave_01.tres",
				"res://scripts/data/level3_wave_02.tres",
				"res://scripts/data/level3_wave_03.tres",
				"res://scripts/data/level3_wave_04.tres",
			],
			"note": "P1 尚未交付 I-1-5，暂复用 I-1-3 的图与波次；补图后只改这一行",
		},
	]


## 取某一站的内容。关号越界时退回最后一关，并说明原因——
## 宁可让玩家多打一遍最后一关，也不要抛空字典让整个战斗装不起来。
static func entry_for(station_index: int) -> Dictionary:
	var all := levels()
	if all.is_empty():
		return {}
	if station_index < 0:
		push_warning("BattleLevelTable: 关号 %d 是负数，按第 1 站处理" % station_index)
		return all[0]
	if station_index >= all.size():
		push_warning("BattleLevelTable: 关号 %d 超出关卡表（共 %d 站），按最后一站处理（P1 还没交这一关的图）" % [station_index, all.size()])
		return all[all.size() - 1]
	return all[station_index]


## 本表覆盖到第几站（用于判断还能不能自动换图）。
static func count() -> int:
	return levels().size()
