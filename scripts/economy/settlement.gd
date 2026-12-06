extends Node
## 关卡推进与代币结算（autoload 名：Settlement）。
##
## 负责：开一局、进入某一小关、基地掉点、胜利后把「基地剩余点数」换成代币、推进关号。
## 不负责：胜负判定（P1 发 station_cleared / station_failed）、界面切换（P3 的 Flow）。
##
## 对外接口：
##   Settlement.start_run(deck_id)          选完牌组、进战斗前调用一次；deck_id 传 &"" 表示跳过选择
##   Settlement.begin_current_station()     战斗场景 _ready 里调用，本关状态就位后才发 station_started
##   Settlement.advance_to_next_station()   一般由 shop_closed 自动触发，也可手动调
##
## 重要：station_started 是在场景加载前发出的，P1 / P3 的节点 _ready 里请直接读 GameState，
## 不要依赖收到这条信号——那时场景还不存在。

const ECONOMY_PATH := "res://data/economy.json"
## 用 preload 而不是全局 class_name：新加的脚本即使没被编辑器重新扫描也能跑，
## 队友拉分支后直接 --headless 跑测试不会因为 global_script_class_cache 没更新而报错。
const EconomyConfig := preload("res://scripts/economy/economy_config.gd")

## 配置里查不到某一关时的保守兜底。正常不会走到：stations 由 EconomyConfig 校验过。
const FALLBACK_STATION_BASE_POINTS := 20

var _config: Dictionary = {}
var _stations: Array = []
## 已经结算过的关号。用来挡住同一关重复发来的 station_cleared，
## 否则同一条信号被 P1 和调试脚本各发一次，代币就会翻倍。
var _settled_index: int = -1


func _ready() -> void:
	_config = JsonConfig.load_dict(ECONOMY_PATH)
	_stations = JsonConfig.get_array(_config, "stations")
	GameState.total_stations = maxi(_stations.size(), 1)

	# 先注入费用/代币上限，再校验配置：上限会立刻生效，坏配置只报告不阻断。
	EconomyConfig.apply_limits()
	EconomyConfig.report()

	SignalBus.station_cleared.connect(_on_station_cleared)
	SignalBus.station_failed.connect(_on_station_failed)
	SignalBus.base_lost.connect(_on_base_lost)
	SignalBus.base_destroyed.connect(_on_base_destroyed)
	SignalBus.shop_closed.connect(_on_shop_closed)


# ============================================================
# 对外接口
# ============================================================

## 开一局：状态清零 → 装配起始牌组 → 通知全队。
## 调用方：P3 的选牌组界面。跳过选择时 deck_id 传 &""。
func start_run(deck_id: StringName) -> void:
	GameState.reset_run()
	GameState.total_stations = maxi(_stations.size(), 1)
	# 2026-12-03 方案 C：A 是基础塔恒解锁；B/C 靠塔牌解锁（商店买或牌组自带）。
	# 塔牌被消耗后解锁不会撤回（解锁是独立状态）。
	GameState.unlock_tower(&"A")
	Cards.apply_start_deck(deck_id)
	SignalBus.run_started.emit()


## 本关状态就位。由战斗场景的 _ready 调用，保证 Fee 的产费、P3 的血条都在本关开始时才启动。
func begin_current_station() -> void:
	_settled_index = -1
	GameState.begin_station(GameState.station_index, _base_points_for(GameState.station_index))


## 进入下一小关。已经是最后一关时返回 false，本轮结束（通关界面由 P3 处理）。
func advance_to_next_station() -> bool:
	if GameState.station_index + 1 >= GameState.total_stations:
		return false
	GameState.station_index += 1
	return true


# ============================================================
# 信号处理
# ============================================================

## 基地被普通敌人打空 → 按配置扣点。
## P1 当前只在基地 HP 归零时发一次 base_lost，所以默认一次扣光该基地的 3 点；
## 等 P1 改成「每漏一个敌人扣 1 点」后，把 economy.json 的 base_lost_deduction 改成 1。
func _on_base_lost(_base_id: int) -> void:
	var deduction := JsonConfig.get_int(_config, "base_lost_deduction", 1)
	# 兼容窗口：正式 battle_runner 还没调 configure_points 时，基地仍是 100 血，
	# base_lost 只在基地打空时发一次，必须按「一个基地」扣 3 点；points_mode 后扣 1。
	if not _battle_uses_points_mode():
		deduction = JsonConfig.get_int(_config, "legacy_base_lost_deduction", 3)
	GameState.change_base_points(-maxi(deduction, 1))


## 当前战斗场景里的基地是否已启用 points_mode。
## 只是为了兼容 P3 尚未接 configure_points 的 main；接好后自动返回 true。
func _battle_uses_points_mode() -> bool:
	var scene := get_tree().current_scene
	if scene == null:
		return true # 单元测试/无战斗场景：按新口径
	var bases := scene.find_children("*", "BattleBase", true, false)
	if bases.is_empty():
		return true
	for node in bases:
		if bool(node.get("points_mode")):
			return true
	return false


## Boss 直接摧毁基地 → 扣掉该基地剩余点数（具体数值由 P1 传，P2 只结算）。
func _on_base_destroyed(_base_id: int, points_lost: int) -> void:
	GameState.change_base_points(-maxi(points_lost, 0))


## 本关胜利：按基地剩余点数结算代币。同一关只结算一次。
func _on_station_cleared(station_index: int) -> void:
	if station_index != GameState.station_index:
		push_warning("Settlement: 收到第 %d 关的胜利信号，但当前是第 %d 关，已忽略" % [
			station_index, GameState.station_index,
		])
		return
	if _settled_index == station_index:
		push_warning("Settlement: 第 %d 关已经结算过，重复信号已忽略" % station_index)
		return
	_settled_index = station_index
	GameState.stations_cleared += 1
	var gained := _compute_tokens(true)
	GameState.last_station_reward = gained
	_award_tokens(gained)
	SignalBus.station_settled.emit(station_index, gained)


## 本关失败：不结算代币，只把"本关到此为止"告诉界面。
func _on_station_failed(station_index: int) -> void:
	if station_index != GameState.station_index:
		return
	if _settled_index == station_index:
		return
	_settled_index = station_index
	GameState.last_station_reward = 0
	SignalBus.station_settled.emit(station_index, 0)


## 商店关门 = 玩家买完了，推进到下一关。
func _on_shop_closed() -> void:
	advance_to_next_station()


# ============================================================
# 结算公式（数值全部来自 data/economy.json）
# ============================================================

func _compute_tokens(cleared: bool) -> int:
	if not cleared:
		return JsonConfig.get_int(_config, "settlement/fail_bonus", 0)
	var bonus := JsonConfig.get_int(_config, "settlement/clear_base_bonus", 0)
	var per_point := JsonConfig.get_float(_config, "settlement/tokens_per_base_point", 0.0)
	var gained := JsonConfig.round_half_up(bonus + float(GameState.base_points) * per_point)
	# 单关上限：防止某关基地点数配错或公式系数被改大后代币暴涨。
	var cap := JsonConfig.get_int(_config, "settlement/max_tokens_per_station", 0)
	if cap > 0:
		gained = mini(gained, cap)
	return maxi(gained, 0)


func _award_tokens(amount: int) -> void:
	if amount <= 0:
		return
	GameState.tokens += amount
	SignalBus.tokens_changed.emit(GameState.tokens)


func _base_points_for(station_index: int) -> int:
	for entry in _stations:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var station: Dictionary = entry
		if int(station.get("index", -1)) == station_index:
			return int(station.get("base_points", 0))
	# 配置里没有这一关（例如关数被改动过），给一个保守值而不是 0：0 会让本关直接失败。
	push_warning("Settlement: data/economy.json 的 stations 里没有第 %d 关，按 %d 点兜底" % [station_index, FALLBACK_STATION_BASE_POINTS])
	return FALLBACK_STATION_BASE_POINTS






