extends CanvasLayer
## 战斗内 HUD：只显示数字，不计算任何数值。
##
## 数据来源分两处，都必须遵守：
## - 余额与基地点数：读 GameState（P2 写的），只在收到信号时刷新
## - 波次总数：读 data/waves/index.json（Godot 只读文件，不算写状态）
##
## 为什么不在 _process 里每帧轮询 GameState：轮询会让「谁改了值」这件事
## 变得不可追，信号才是唯一可靠的刷新时机；轮询只在信号漏发时掩盖 bug。

## 波次索引文件。只在「没人告诉 HUD 本关几波」时兜底。
##
## 为什么不以它为准：这个文件是**单关**的索引（`level: 1`），
## 而 P1 每关用的是自己的波次资源（`test_wave_0X.tres` / `level2_wave_0X.tres`）。
## 第二关有 4 波、这份索引写的是 3，只对着它显示就会出现「第 4 波 / 共 3 波」。
## 所以真正的波次总数由战斗装配器在开波前调 set_total_waves() 告诉 HUD。
const WAVE_INDEX_PATH := "res://data/waves/index.json"

## SignalBus.wave_started 的序号是否从 0 开始。P1 若改成从 1 开始，只改这一处。
const WAVE_IS_ZERO_BASED := true

var _total_waves: int = 0
var _current_wave: int = 0
var _has_battle_started: bool = false
## 总数是否已由外部（战斗装配器）告知。告知过就不再读 JSON 覆盖。
var _total_from_source: bool = false

## 波次栏被固定成一句话时的内容（Boss 战用）。空字符串表示走正常计数。
var _wave_text_override: String = ""

## 「未开战」左边的开战提示（布置阶段的倒计时）。空字符串表示不显示。
## 只由装配器通过 set_wave_hint() 写，HUD 自己不推算还剩多少秒——
## 倒计时的唯一真相在装配器的 _auto_start_left 里，界面只负责显示。
var _wave_hint: String = ""

@onready var _fee_label: Label = %FeeLabel
@onready var _tokens_label: Label = %TokensLabel
@onready var _wave_hint_label: Label = %WaveHintLabel
@onready var _wave_label: Label = %WaveLabel
@onready var _base_label: Label = %BaseLabel
@onready var _station_label: Label = %StationLabel


func _ready() -> void:
	_total_waves = _read_total_waves()

	# 只订阅这几个信号。多听一个信号，界面就可能和真正的数据源抢着刷新。
	SignalBus.fee_changed.connect(_on_fee_changed)
	SignalBus.tokens_changed.connect(_on_tokens_changed)
	SignalBus.wave_started.connect(_on_wave_started)
	SignalBus.base_lost.connect(_on_base_lost)
	# 基地点数的**真实写入口**是 P2 的 GameState.change_base_points()，它发的是 base_points_changed。
	# base_lost 只是 P1 报「一座基地被打掉」，P2 收到后才扣点。两条都订：
	# 只订 base_lost 时，任何不经 base_lost 的扣点（例如配置改动、直接调用）HUD 就不会更新。
	SignalBus.base_points_changed.connect(_on_base_points_changed)
	# 关号与基地点数各有两条来源，都必须订：
	#   station_started → 进新关时关号会变，这一条是关号的唯一来源
	SignalBus.station_started.connect(_on_station_started)

	_refresh_all()


## 由战斗装配器在开波前调用，告诉 HUD 本关真正有几波。
##
## 为什么这个值必须由场景给、不能自己读：P1 的波次表在
## `scripts/data/test_wave_0X.tres`（第二关是 `level2_wave_0X.tres`），
## 它是编辑器里的 Resource，HUD 没有任何可靠路径知道「本关加载了哪几个」。
## 而 `data/waves/index.json` 是单关索引（`level: 1`），拿它当通用答案，
## 第二关就会显示「第 4 波 / 共 3 波」。
##
## 同一个方法也用于「重新开局」：再次调用会把当前波次清回未开战状态。
func set_total_waves(total: int) -> void:
	if total <= 0:
		push_warning("HUD.set_total_waves: 收到 %d，忽略（总数必须大于 0）" % total)
		return
	_total_waves = total
	_total_from_source = true
	_has_battle_started = false
	_current_wave = 0
	# 换关时把上一关固定下来的那句话（Boss 战）撤掉，否则普通关也会显示「Boss 战」。
	_wave_text_override = ""
	# 换关/重开时先把开战提示清掉，等装配器重新倒计时再写。
	set_wave_hint("")
	_refresh_wave()


## 直接把波次栏写成一句话（Boss 战用）。
##
## 为什么不是「set_total_waves(1)」凑数：Boss 关根本没有波次推进，
## 写「第 1 波 / 共 1 波」会让玩家站着等第二波，而实际上按空格就开始打了。
## 为什么需要 `_wave_text_override`：`wave_started` 到达时 `_refresh_wave()`
## 会把文案覆盖回「第 X 波 / 共 Y 波」，Boss 关只要一开打就又变回普通关的样子。
func set_wave_text(text: String) -> void:
	_wave_text_override = text
	_wave_label.text = text


## 撤掉 set_wave_text() 写的那句话，回到正常的波次计数。
## 同一局里不会用到（一关打完就换场景），但重新调用 set_total_waves() 时
## 必须顺手清掉，否则「上一关是 Boss、这一关是普通关」会一直显示 Boss 战。
func clear_wave_text() -> void:
	_wave_text_override = ""


## 「未开战」左边那截提示（布置阶段的「空格开战 · 还剩 N 秒自动开战」）。
## 传空字符串就是不显示。倒计时归装配器管，HUD 只负责画。
func set_wave_hint(text: String) -> void:
	_wave_hint = text
	if _wave_hint_label == null:
		return
	_wave_hint_label.text = text
	_wave_hint_label.visible = text != ""


# ---------------------------------------------------------------- 刷新逻辑


func _refresh_all() -> void:
	_fee_label.text = "费用 %d" % GameState.fee
	_tokens_label.text = "代币 %d" % GameState.tokens
	_refresh_base()
	_refresh_wave()
	_refresh_station()


## 基地点数显示成「基地 当前 / 本关总点数」。
##
## 为什么带分母（P2 对接单 P2-5）：接上 configure_points 之后每关是被打穿的，
## 只写「基地 3」玩家不知道 3 是好还是快没了。GameState.base_total_points 就是本关
## 初始总点数（三个基地 ×3 点 = 9），不用界面自己乘基地数。
##
## 为什么 total 为 0 时退回不带分母的写法：0 会显示成「基地 0 / 0」，
## 那是「数据没到位」而不是「血空了」，看起来像游戏坏了。
func _refresh_base() -> void:
	var current := GameState.base_points
	var total := GameState.base_total_points
	if total > 0:
		_base_label.text = "基地 %d / %d" % [current, total]
	else:
		_base_label.text = "基地 %d" % current


## 「第 X / Y 站」。X 从 1 起显示（GameState.station_index 从 0 起）。
##
## 为什么这里直接读 GameState 而不只靠信号：
## station_started 是在场景加载**之前**发出的（见 settlement.gd 第 12–13 行的注释），
## HUD 的 _ready 时那条信号早过去了，只订信号会永远停在初始文案。
## 信号仍在订——它负责「一局中途换关」时的刷新。
func _refresh_station() -> void:
	var index := GameState.station_index
	var total := GameState.total_stations
	if total > 0:
		_station_label.text = "第 %d / %d 站" % [index + 1, total]
	else:
		# 总关数读不到（P2 的 economy.json 里 stations 为空）时不要编一个数字。
		_station_label.text = "第 %d 站" % (index + 1)


func _refresh_wave() -> void:
	# 波次栏被固定成一句话时（Boss 战），任何刷新都不要覆盖它。
	# 这条必须排在最前：Boss 关里 wave_started 也会来（BossDirector 开局发一条），
	# 落到下面任一条分支都会把「Boss 战」改回「第 1 波」。
	if _wave_text_override != "":
		_wave_label.text = _wave_text_override
		return
	if not _has_battle_started:
		_wave_label.text = "未开战"
		return
	if _total_waves > 0:
		# 当前波次超过总数是数据源接错了（例如 P1 的表有 4 波、有人告诉 HUD 3 波）。
		# 照样显示真数，但留一条警告——盖掉它只会让问题更难查。
		if _current_wave > _total_waves:
			push_warning(
				"HUD: 当前波次 %d 超过总数 %d，波次总数来源可能不对"
				% [_current_wave, _total_waves]
			)
		_wave_label.text = "第 %d 波 / 共 %d 波" % [_current_wave, _total_waves]
	else:
		# 读不到真实总数时不要把总数编成 1，宁可少显示一半。
		_wave_label.text = "第 %d 波" % _current_wave
		push_warning("HUD: 本关波次总数未知（既没有 set_total_waves，也读不到 %s）" % WAVE_INDEX_PATH)


func _on_fee_changed(value: int) -> void:
	_fee_label.text = "费用 %d" % value


func _on_tokens_changed(value: int) -> void:
	_tokens_label.text = "代币 %d" % value


func _on_wave_started(wave_index: int) -> void:
	_has_battle_started = true
	_current_wave = wave_index + 1 if WAVE_IS_ZERO_BASED else wave_index
	_refresh_wave()


func _on_base_lost(_base_id: int) -> void:
	# 基地点数由 P1 扣、P2 写，这里只重新读一次，不自己减。
	_refresh_base()


## 进入某一小关。关号在这里刷新。
## 第二个参数 base_points 我没有直接用：真正的余额以 GameState 为准，
## 信号参数只是发信号那一刻的快照，读状态永远比读参数可靠。
func _on_station_started(_station_index: int, _base_points: int) -> void:
	_refresh_station()
	_refresh_base()


## 基地点数变化（P2 的 GameState.change_base_points / begin_station 发出）。
## 两个参数里 value 是当前值、total 是本关初始值；两个都用上——
## total 就是显示器上的分母，这样「基地 6 / 9」能自己说清掉了多少。
func _on_base_points_changed(_value: int, _total: int) -> void:
	# 参数只是发信号那一刻的快照，重新读一次状态再画，避免两次信号交错时画出旧值。
	_refresh_base()


# ---------------------------------------------------------------- 读配置


func _read_total_waves() -> int:
	# 装配器已经告诉过本关几波，就不要用单关索引去覆盖它。
	# 这一条是第二关显示「第 4 波 / 共 3 波」的成因，别再放开。
	if _total_from_source:
		return _total_waves
	if not FileAccess.file_exists(WAVE_INDEX_PATH):
		return 0
	var f := FileAccess.open(WAVE_INDEX_PATH, FileAccess.READ)
	if f == null:
		push_error("HUD: 打不开 %s，错误码 %d" % [WAVE_INDEX_PATH, FileAccess.get_open_error()])
		return 0
	var text := f.get_as_text()
	f.close()

	var data: Variant = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		push_error("HUD: %s 不是合法 JSON 对象" % WAVE_INDEX_PATH)
		return 0

	var total: Variant = data.get("total_waves")
	if typeof(total) != TYPE_FLOAT and typeof(total) != TYPE_INT:
		push_error("HUD: %s 缺少 total_waves 或类型不对" % WAVE_INDEX_PATH)
		return 0
	return int(total)
