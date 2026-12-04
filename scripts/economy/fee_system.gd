extends Node
## 费用系统（autoload 名：Fee）—— 战斗内「费用」这一轨的唯一入口。
##
## 负责：开局额度、基地定时产费、击杀奖励、建造扣费、拆塔退款、余额不足判定。
## 不负责：代币（那是 Shop）、胜负判定（那是 P1 发信号、Settlement 结算）。
##
## 铁律：费用与代币是两条轨道。这里只碰 GameState.fee，一行都不碰 GameState.tokens。
##
## 防膨胀（见 docs/economy-model.md 第 5 节）：
##   1. 每关重置，上一关余额不带入下一关；
##   2. 基地产费有次数上限，拖时间不能无限刷；
##   3. 退款 = 造价 × 比例 − 手续费，且不超过造价 × 上限比例（<100%），建拆必亏；
##   4. 同一 enemy_id 一关只结算一次击杀奖励，挡住重复信号；
##   5. 余额由 GameState 的 setter 夹在 [0, fee_cap]，不会为负也不会溢出。
##
## 对外接口（P1 / P3 调用）：
##   Fee.try_spend(cost, &"build")       建造前扣费，返回 false 表示余额不足，不要建塔
##   Fee.get_tower_cost(&"A")            查造价（数据在 data/towers/towers.json）
##   Fee.get_refund_amount(&"A")         只算退款额，不加费（适配器用）
##   Fee.refund_tower(&"A")              算退款并加费，返回实际退回金额
##   Fee.add_fee(amount, &"bonus")       其它来源加费（预留）
##   Fee.can_afford(cost)                只查询不扣费

const ECONOMY_PATH := "res://data/economy.json"
const TOWERS_PATH := "res://data/towers/towers.json"
const ENEMIES_PATH := "res://data/enemies/enemies.json"
## 奖励公式。单独成文件，测试和配置校验也用它，避免三处各写一份。
const KillReward := preload("res://scripts/economy/kill_reward.gd")

## 配置缺失时的保守回退：宁可少给钱，也不能凭空造钱。
## 正常值全部来自 data/economy.json，改数值不要改这里。
const FALLBACK_INITIAL_FEE := 0
const FALLBACK_KILL_REWARD := 0
const FALLBACK_REFUND_RATIO := 0.0
const FALLBACK_REFUND_CAP_RATIO := 1.0
const FALLBACK_PASSIVE_AMOUNT := 0
const FALLBACK_PASSIVE_INTERVAL := 0.0
const FALLBACK_MAX_TICKS := 0

# ---- 配置读出来的值，全部来自 data/，代码里不写死 ----
var _initial_fee: int = FALLBACK_INITIAL_FEE
var _passive_enabled: bool = false
var _passive_amount: int = FALLBACK_PASSIVE_AMOUNT
var _passive_interval: float = FALLBACK_PASSIVE_INTERVAL
var _passive_max_ticks: int = FALLBACK_MAX_TICKS
var _kill_reward_default: int = FALLBACK_KILL_REWARD
var _kill_dedupe: bool = true
var _sell_refund_ratio: float = FALLBACK_REFUND_RATIO
var _sell_refund_cap_ratio: float = FALLBACK_REFUND_CAP_RATIO
var _sell_refund_fee: int = 0

## 基地产费计时器。只在战斗内有意义：station_started 开启，station_cleared / failed 关闭。
var _income_timer: Timer
## 本关已经产了几次费。用于产费次数上限。
var _passive_ticks: int = 0
## 本关已经结算过的敌人 id。用于击杀奖励去重。
var _killed_ids: Dictionary = {}


func _ready() -> void:
	_load_config()
	_income_timer = Timer.new()
	_income_timer.name = "PassiveIncomeTimer"
	_income_timer.one_shot = false
	_income_timer.timeout.connect(_on_income_tick)
	add_child(_income_timer)

	SignalBus.station_started.connect(_on_station_started)
	SignalBus.station_cleared.connect(_on_station_ended)
	SignalBus.station_failed.connect(_on_station_ended)
	SignalBus.enemy_killed.connect(_on_enemy_killed)
	SignalBus.tower_built.connect(_on_tower_built)


func _load_config() -> void:
	var economy := JsonConfig.load_dict(ECONOMY_PATH)
	_initial_fee = JsonConfig.get_int(economy, "fee/initial_fee", FALLBACK_INITIAL_FEE)
	_passive_enabled = JsonConfig.get_bool(economy, "fee/passive_income/enabled", false)
	_passive_amount = JsonConfig.get_int(economy, "fee/passive_income/amount", FALLBACK_PASSIVE_AMOUNT)
	_passive_interval = JsonConfig.get_float(economy, "fee/passive_income/interval", FALLBACK_PASSIVE_INTERVAL)
	_passive_max_ticks = JsonConfig.get_int(economy, "fee/passive_income/max_ticks", FALLBACK_MAX_TICKS)
	_kill_reward_default = JsonConfig.get_int(economy, "fee/kill_reward_default", FALLBACK_KILL_REWARD)
	_kill_dedupe = JsonConfig.get_bool(economy, "fee/kill_reward_dedupe", true)
	_sell_refund_ratio = JsonConfig.get_float(economy, "fee/sell_refund_ratio", FALLBACK_REFUND_RATIO)
	_sell_refund_cap_ratio = JsonConfig.get_float(economy, "fee/sell_refund_cap_ratio", FALLBACK_REFUND_CAP_RATIO)
	_sell_refund_fee = JsonConfig.get_int(economy, "fee/sell_refund_fee", 0)


# ============================================================
# 对外接口
# ============================================================

## 能否付得起。只查不改，P1 想在按钮上置灰时用它。
func can_afford(cost: int) -> bool:
	return GameState.fee >= cost


## 扣费。返回 false 表示余额不足，调用方（P1）必须放弃本次建造。
## 为什么先查后扣而不是"扣了再说"：建造失败要能原样退回，而不是在别处补一笔。
func try_spend(cost: int, reason: StringName = &"build") -> bool:
	if cost <= 0:
		return true
	if GameState.fee < cost:
		SignalBus.fee_insufficient.emit(cost, GameState.fee)
		return false
	GameState.fee -= cost
	SignalBus.fee_spent.emit(cost, reason)
	SignalBus.fee_changed.emit(GameState.fee)
	return true


## 加费。reason 用 &"passive" / &"kill" / &"refund" / &"bonus"。
## 返回实际到账金额：被上限截断时按实际值发信号，界面数字不会和余额对不上。
func add_fee(amount: int, reason: StringName = &"bonus") -> int:
	if amount <= 0:
		return 0
	var before := GameState.fee
	GameState.fee += amount
	var gained := GameState.fee - before
	if gained <= 0:
		return 0
	SignalBus.fee_gained.emit(gained, reason)
	SignalBus.fee_changed.emit(GameState.fee)
	return gained


## 拆塔退款：按 towers.json 的造价 × data/economy.json 的比例算，再减手续费，
## 最后被「造价 × 上限比例」截断。比例只存在 P2 的数据里，所以由 P2 算。
## 返回实际退回的金额；塔型不认识时返回 0 并警告。
func refund_tower(tower_type: StringName) -> int:
	var refund := get_refund_amount(tower_type)
	if refund <= 0:
		push_warning("Fee.refund_tower: 塔型 %s 不可退款（未知塔型或比例为 0）" % tower_type)
		return 0
	return add_fee(refund, &"refund")


## 只算退款额，不加费。给 BuildEconomyBridge 做幂等与上限判断用。
func get_refund_amount(tower_type: StringName) -> int:
	var cost := get_tower_cost(tower_type)
	if cost <= 0:
		return 0
	var raw := JsonConfig.round_half_up(float(cost) * _sell_refund_ratio) - _sell_refund_fee
	var limit := JsonConfig.round_half_up(float(cost) * _sell_refund_cap_ratio)
	return clampi(raw, 0, limit)


## 塔的建造费用。数据来自 data/towers/towers.json；未知塔型返回 0。
## P1 的 TowerData 里也有一份 cost，两边不一致时以这里（P2 的配置）为准。
func get_tower_cost(tower_type: StringName) -> int:
	var towers := JsonConfig.load_dict(TOWERS_PATH)
	for entry in JsonConfig.get_array(towers, "towers"):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var tower: Dictionary = entry
		if String(tower.get("id", "")) == String(tower_type):
			return int(tower.get("cost", 0))
	return 0


## 本关初始费用（给界面/测试看，不要拿来改状态）。
func get_initial_fee() -> int:
	return _initial_fee


## 单个敌人能提供的击杀费用（P1 传 0 时的兜底值，取 economy.json 的默认值）。
func get_kill_reward() -> int:
	return _kill_reward_default


## 按敌人类型查击杀奖励（2026-12-03 主策划口径：击杀所得按敌人强度决定）。
## 奖励不是写死的表，而是由 data/economy.json 的 kill_reward 从敌人面板算出来：
## 血量基准 + 特殊能力加成 + 取整/夹紧。调敌人血量后奖励自动跟着变。
## 未知类型返回 economy.json 的兜底值 50，保证不会因为配置漏项少发钱。
func get_kill_reward_for(enemy_type: StringName) -> int:
	var enemies := JsonConfig.load_dict(ENEMIES_PATH)
	var config := JsonConfig.get_dict(JsonConfig.load_dict(ECONOMY_PATH), "kill_reward")
	for entry in JsonConfig.get_array(enemies, "enemies"):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var enemy: Dictionary = entry
		if String(enemy.get("id", "")) == String(enemy_type):
			return KillReward.resolve(enemy, config)
	if String(enemy_type) != "":
		push_warning("Fee: 未知敌人类型 %s，击杀奖励按 %d 兜底" % [enemy_type, _kill_reward_default])
	return _kill_reward_default


## 全部敌人的当前击杀奖励，给策划/测试对照用：{"A": 50, "B": 45, "C": 65}。
func get_kill_reward_preview() -> Dictionary:
	var enemies := JsonConfig.load_dict(ENEMIES_PATH)
	var config := JsonConfig.get_dict(JsonConfig.load_dict(ECONOMY_PATH), "kill_reward")
	var result: Dictionary = {}
	for entry in JsonConfig.get_array(enemies, "enemies"):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var enemy: Dictionary = entry
		result[String(enemy.get("id", ""))] = KillReward.resolve(enemy, config)
	return result

## 打满产费上限能拿到的总费用，测试与模拟用。
func get_passive_cap() -> int:
	if not _passive_enabled or _passive_max_ticks <= 0:
		return 0
	return _passive_amount * _passive_max_ticks


# ============================================================
# 信号处理（P1 发来的战斗事实）
# ============================================================

func _on_station_started(_station_index: int, _base_points: int) -> void:
	# 新的一关：费用从初始额度重新开始，上一关剩的余额不带过来。
	GameState.fee = _initial_fee
	SignalBus.fee_changed.emit(GameState.fee)
	_passive_ticks = 0
	_killed_ids.clear()
	_start_passive_income()


func _on_station_ended(_station_index: int) -> void:
	# 本关结束就停产费，避免结算界面上数字还在跳。
	_income_timer.stop()


## 击杀奖励。reward 由 CombatFactsBridge 按敌人类型查 data/enemies 后传入；
## 传 0 时按 economy.json 的默认值兜底。同一个 enemy_id 一关只算一次：
## P1 若在死亡动画里重复发信号，费用会翻倍。
func _on_enemy_killed(enemy_id: int, reward: int) -> void:
	if _kill_dedupe and enemy_id != 0:
		if _killed_ids.has(enemy_id):
			push_warning("Fee: 敌人 %d 的击杀奖励重复上报，已忽略" % enemy_id)
			return
		_killed_ids[enemy_id] = true
	GameState.note_enemy_killed()
	add_fee(reward if reward > 0 else _kill_reward_default, &"kill")


## 建塔成功（P1 判定后发的）。这里只记统计，不碰费用（扣费已由 try_spend 完成）。
func _on_tower_built(_tower_id: int, _tower_type: StringName) -> void:
	GameState.note_tower_built()


# ============================================================
# 基地定时产费
# ============================================================

func _start_passive_income() -> void:
	if not _passive_enabled or _passive_amount <= 0 or _passive_interval <= 0.0:
		return
	_income_timer.wait_time = _passive_interval
	_income_timer.start()


func _on_income_tick() -> void:
	# 次数上限：到点就停，拖时间不能继续刷费。
	if _passive_max_ticks > 0 and _passive_ticks >= _passive_max_ticks:
		_income_timer.stop()
		return
	# 产能强化只放大当前这一跳，不突破总上限。
	var amount := int(round(float(_passive_amount) * Shop.get_income_multiplier()))
	add_fee(maxi(amount, 1), &"passive")
	_passive_ticks += 1
	if _passive_max_ticks > 0 and _passive_ticks >= _passive_max_ticks:
		_income_timer.stop()

