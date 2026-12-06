extends Control
## 结算面板：一关打完，告诉玩家「这关结果」并把他送去下一步。
##
## 图纸（plan-v2.0-master.docx）对这个界面的要求：
##   胜利 → 按基地剩余点数结算代币，然后进商店
##   失败 → 一次失败结束本轮挑战，整局从头开始
##
## 三种结果，不是两种：胜利后还有商店要走，但**最后一关的胜利没有下一条路**——
## 那一关赢下来就是本轮通关，再送去商店也没有下一关可打。所以分成
##   胜利（还有下一关）/ 胜利且是最后一关（通关）/ 失败
## 这个区分由 Flow.last_result_final 提供，面板不自己判「是不是最后一关」，
## 因为面板 _ready 时关号可能已经被推进过，自己判会得到相反答案。
##
## 数值全部来自 P2，本脚本一个数都不算：
##   GameState.last_station_reward  本关到账的代币（失败时是 0）
##   GameState.tokens               代币余额
##   GameState.base_points / base_total_points   基地剩余 / 本关初始
##   GameState.enemies_killed / towers_built / stations_cleared   统计
##   Flow.last_result_clear         本关是赢是输（由 Flow 收到 P1 的信号后设好）
##   Flow.last_result_final         这一关是不是最后一关（同上）
##
## 为什么还要订 station_settled：
## 场景切换是延迟到帧末执行的，而 Settlement 也订了同一个 station_cleared。
## autoload 顺序里 Flow 排在 Settlement 前面，所以「先切场景、后结算数值」，
## 本面板 _ready 时不保证 last_station_reward 已经写好。
## 两边都做——_ready 先读一次（信号已到时这就是正确值），
## 再订 station_settled 补一次（信号晚到时也能刷对）。只读不写，重复刷新无副作用。

## 玩家决定离开结算面板。参数为 true 表示「进商店」，false 表示「重开整局」。
signal continue_requested(go_to_shop: bool)

## 代币符号。与 scripts/ui/shop/price_label.gd 的 CURRENCY_MARK 保持一致，
## 两处字符不同会让玩家以为是两种货币。
const CURRENCY_MARK := "◈"

const COLOR_WIN := Color(0.95, 0.82, 0.48, 1.0)
const COLOR_LOSE := Color(0.92, 0.55, 0.50, 1.0)
const COLOR_MUTED := Color(0.72, 0.76, 0.82, 1.0)

@onready var _title_label: Label = %TitleLabel
@onready var _station_label: Label = %StationLabel
@onready var _reward_label: Label = %RewardLabel
@onready var _base_label: Label = %BaseLabel
@onready var _kill_label: Label = %KillLabel
@onready var _tower_label: Label = %TowerLabel
@onready var _cleared_label: Label = %ClearedLabel
@onready var _tokens_label: Label = %TokensLabel
@onready var _continue_button: Button = %ContinueButton
@onready var _hint_label: Label = %HintLabel


func _ready() -> void:
	SignalBus.station_settled.connect(_on_station_settled)
	_continue_button.pressed.connect(_on_continue_pressed)
	_refresh()
	_continue_button.grab_focus()
	# 结算面板是「面板开」（清单 SFX-UI-05）。注意**不播 UI-08 确认决定**：
	# 那一条给玩家按「确认开局」这类主动选择用；结算面板是结果呈现，不请玩家决定。
	# 胜利/失败的乐句由 audio_feedback 订阅 station_cleared / station_failed 播，
	# 与面板打开音是两件事，会叠着响——这是清单要的效果（先乐句后面板）。
	_wire_ui_audio()


func _wire_ui_audio() -> void:
	var flow := get_node_or_null("/root/Flow")
	if flow == null or not flow.has_method("get_audio_feedback"):
		return
	var fb = flow.get_audio_feedback()
	if fb == null:
		return
	fb.play_panel_open()


# ---------------------------------------------------------------- 刷新


func _refresh() -> void:
	_fill_title()
	_fill_station()
	_fill_reward()
	_fill_stats()
	_fill_buttons()


## 标题与配色一起定：通关/胜利金色、失败红色，玩家一眼看出结果，
## 不必读文字。颜色和文字分两处设置容易改了一处忘了另一处。
func _fill_title() -> void:
	if Flow.last_result_clear and Flow.last_result_final:
		# 「通关」和「本关胜利」是两件事：前者是本轮结束，后者是还得接着打。
		# 用同一句话会让玩家以为还有下一关，站在结算面板前等一个不会来的按钮。
		_title_label.text = "本轮通关"
		_title_label.add_theme_color_override("font_color", COLOR_WIN)
	elif Flow.last_result_clear:
		_title_label.text = "本关胜利"
		_title_label.add_theme_color_override("font_color", COLOR_WIN)
	else:
		_title_label.text = "本关失败"
		_title_label.add_theme_color_override("font_color", COLOR_LOSE)


## 站号只在显示层 +1（GameState 从 0 起）。失败时也要显示站号，
## 因为玩家要知道「倒在哪一站」。
func _fill_station() -> void:
	var index := GameState.station_index
	var total := GameState.total_stations
	if total > 0:
		_station_label.text = "第 %d / %d 站" % [index + 1, total]
	else:
		# 总关数读不到时不要编一个数字，宁可只显示当前站。
		_station_label.text = "第 %d 站" % (index + 1)


## 「本关获得 X 代币」是这张面板最重要的数字，单独一行、放大、金色。
## 失败时写清「没有代币入账」而不是显示 ◈ 0——0 看起来像结算逻辑坏了。
func _fill_reward() -> void:
	var gained := GameState.last_station_reward
	if Flow.last_result_clear and gained > 0:
		_reward_label.text = "本关获得 %s %d 代币" % [CURRENCY_MARK, gained]
		_reward_label.add_theme_color_override("font_color", COLOR_WIN)
	elif Flow.last_result_clear:
		# 赢了但结算为 0（例如基地点数归零后又被判定胜利）：不假装有奖励。
		_reward_label.text = "本关没有代币入账"
		_reward_label.add_theme_color_override("font_color", COLOR_MUTED)
	else:
		_reward_label.text = "本轮挑战结束，没有代币入账"
		_reward_label.add_theme_color_override("font_color", COLOR_LOSE)


func _fill_stats() -> void:
	# 基地剩余 / 本关初始。初始为 0 说明没走过 begin_station，
	# 这时只报剩余值，不显示「12 / 0」这种自相矛盾的写法。
	if GameState.base_total_points > 0:
		_base_label.text = "基地剩余 %d / %d" % [GameState.base_points, GameState.base_total_points]
	else:
		_base_label.text = "基地剩余 %d" % GameState.base_points
	_kill_label.text = "击杀 %d" % GameState.enemies_killed
	_tower_label.text = "建塔 %d" % GameState.towers_built
	_cleared_label.text = "已通过 %d 关" % GameState.stations_cleared
	_tokens_label.text = "代币余额 %s %d" % [CURRENCY_MARK, GameState.tokens]


## 按钮文案跟着结果走：通关之后是「观看片尾」，胜利之后是「去商店」，
## 失败之后是「重新开始」。
## 通关后还写「前往商店」会让玩家以为还有下一关要打——实际那一关就是终点，
## 商店开了也没处花，只会把玩家送进一个死循环（这个 bug 已修，见 Flow._on_shop_closed）。
## 通关后写「再开一局」也不对了：点下去先播片尾字幕，重开是在字幕结束之后才选。
func _fill_buttons() -> void:
	if Flow.last_result_clear and Flow.last_result_final:
		_continue_button.text = "观看片尾"
		_hint_label.text = "全部 %d 站都已通过，片尾之后可以重开或退出" % GameState.total_stations
	elif Flow.last_result_clear:
		_continue_button.text = "前往商店"
		_hint_label.text = "商店里可以买塔牌、技能牌与全局升级"
	else:
		_continue_button.text = "重新开始"
		_hint_label.text = "一次失败结束本轮挑战，需要从选牌组重新开始"


func _on_continue_pressed() -> void:
	# 先发信号（留给将来需要在跳转前做点什么的地方），
	# 再交给 Flow 决定去哪。决策不在面板里，见 Flow.continue_from_result 的注释。
	continue_requested.emit(Flow.last_result_clear)
	Flow.continue_from_result(Flow.last_result_clear)


## P2 结算完成时补一次刷新（见文件头「为什么还要订 station_settled」）。
func _on_station_settled(_station_index: int, _tokens_gained: int) -> void:
	_refresh()
