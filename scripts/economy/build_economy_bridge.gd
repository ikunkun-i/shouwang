extends RefCounted
## P1 的 BuildSystem.debit / refund 两个 Callable 的 P2 侧适配器。
##
## 背景：P1 的 scripts/build_system.gd 留了两个依赖注入槽（注释原文
## 「这是 P1 的依赖注入槽……P2 适配器提供 Callable」），签名是
##   debit(stats: TowerData) -> bool     扣费成功才允许建塔
##   refund(tower: BattleTower) -> bool  退款成功才允许释放塔位
## 但 main 分支上没有 P1 的战斗场景，也没有任何东西给这两个槽赋值，所以建塔不扣费、
## 拆塔不退费。本文件就是补上的那一半，不需要把 P1 的 43 个文件合进 P2 分支。
##
## 设计约束（对应 docs/economy-model.md 第 7 节）：
##   1. 只在 P2 自己这一侧记账，不读改 P1 的塔内部状态；
##   2. debit 失败不扣费、成功只按 data/towers/towers.json 的造价扣，不信任调用方传的 cost；
##   3. refund 幂等：同一座塔实例第二次调用直接拒绝，不会重复加费；
##   4. refund 有上限：同类型塔的累计退款不超过累计扣费，建塔没走 debit 的（例如测试预放）退不出钱；
##   5. 余额由 GameState 的 setter 保证不为负，这里再加一层 amount<=0 的拒绝。
##
## 用法（P1 在战斗场景 _ready 里加两行）：
##   const BuildEconomyBridge := preload("res://scripts/economy/build_economy_bridge.gd")
##   BuildEconomyBridge.attach($BuildSystem)
## 之后 P1 的 try_build / try_sell 就会正常扣费、退款，并收到 fee_changed。

const SELF_PATH := "res://scripts/economy/build_economy_bridge.gd"

## 每种塔型累计扣了多少费用。退款上限按它算。
var _spent_by_type: Dictionary = {}
## 每种塔型累计退了多少费用。
var _refunded_by_type: Dictionary = {}
## 已经退过款的塔实例 id，防重复退款。
var _refunded_towers: Dictionary = {}
## 用塔牌免费建的塔数量（按塔型，P1 没传 slot 时的兜底）。
var _card_built_by_type: Dictionary = {}
## 用塔牌免费建的塔（按塔位 slot_id）。拆掉不退费用，因为建的时候没扣费。
var _card_built_slots: Dictionary = {}


## 把本适配器挂到 P1 的 BuildSystem 节点上，返回适配器实例（别让它被回收，脱手后 Callable 会失效）。
static func attach(build_system: Object) -> RefCounted:
	if build_system == null:
		push_error("BuildEconomyBridge.attach: BuildSystem 为空，跳过经济适配")
		return null
	var bridge: RefCounted = (load(SELF_PATH) as GDScript).new()
	# Object.set() 在 Godot 4 里没有返回值，所以不能拿它当成功判据；
	# 设完再从对方读回来确认确实是可调用的 Callable。
	build_system.set("debit", Callable(bridge, "debit"))
	build_system.set("refund", Callable(bridge, "refund"))
	var attached: Variant = build_system.get("debit")
	if not (attached is Callable) or not (attached as Callable).is_valid():
		push_error("BuildEconomyBridge.attach: BuildSystem 没有 debit 槽，P1 的接口变了？")
		return null
	return bridge


## 扣费回调。P1 在位置/占用/朝向都校验通过后调用。
## 返回 false 表示余额不足或塔型非法，P1 必须放弃建塔。
func debit(stats: Variant) -> bool:
	var tower_type := _read_tower_type(stats)
	if tower_type == "":
		push_error("BuildEconomyBridge.debit: 读不到塔型（期待 TowerData.kind 或 Dictionary.kind）")
		return false

	var cost := Fee.get_tower_cost(StringName(tower_type))
	if cost <= 0:
		push_error("BuildEconomyBridge.debit: 未知塔型 %s，拒绝扣费" % tower_type)
		return false

	# P1 的 TowerData 里也带一份 cost。只做一致性检查，扣费永远以 P2 的配置为准，
	# 否则改数值还得两边同步，迟早对不上。
	var claimed := _read_int_property(stats, "cost")
	if claimed > 0 and claimed != cost:
		push_warning("BuildEconomyBridge: 塔 %s 的 cost=%d 与 data/towers 的 %d 不一致，按配置扣费" % [tower_type, claimed, cost])

	if not Fee.try_spend(cost, &"build"):
		return false
	_spent_by_type[tower_type] = int(_spent_by_type.get(tower_type, 0)) + cost
	return true


## 用塔牌免费建塔：消耗手里的一张塔牌，不扣费用（2026-12-03 策划口径）。
## 返回 true 后 P1 直接建塔，不要再调 Fee.try_spend / debit。
## 牌与塔型对不上、手里没有这张牌时返回 false。
func debit_with_card(card_id: StringName, stats: Variant, slot_id: int = -1) -> bool:
	var tower_type := _read_tower_type(stats)
	if tower_type == "":
		push_error("BuildEconomyBridge.debit_with_card: 读不到塔型")
		return false
	if not Cards.consume_tower_card(card_id, StringName(tower_type)):
		return false
	# 优先按塔位记，这样塔被敌人打掉、之后同类型别的塔被拆时不会误判成「免费塔」。
	if slot_id >= 0:
		_card_built_slots[slot_id] = true
	else:
		_card_built_by_type[tower_type] = int(_card_built_by_type.get(tower_type, 0)) + 1
	return true


## 退款回调。P1 在拆除前调用；返回 false 表示不退款，P1 不得释放塔位。
func refund(tower: Variant) -> bool:
	var tower_type := _read_tower_type(tower)
	if tower_type == "":
		push_error("BuildEconomyBridge.refund: 读不到塔型（期待 BattleTower.data.kind）")
		return false

	var instance_id := _instance_id_of(tower)
	if instance_id != 0 and _refunded_towers.has(instance_id):
		push_warning("BuildEconomyBridge.refund: 塔 %d 已经退过款，忽略重复调用" % instance_id)
		return false

	# 用塔牌免费建的塔：拆掉允许，但没有费用可退（当初没扣费）。
	var slot_id := _read_slot_id(tower)
	if slot_id >= 0 and _card_built_slots.has(slot_id):
		_card_built_slots.erase(slot_id)
		if instance_id != 0:
			_refunded_towers[instance_id] = true
		return true
	if slot_id < 0 and int(_card_built_by_type.get(tower_type, 0)) > 0:
		_card_built_by_type[tower_type] = int(_card_built_by_type[tower_type]) - 1
		if instance_id != 0:
			_refunded_towers[instance_id] = true
		return true

	var spent := int(_spent_by_type.get(tower_type, 0))
	var refunded := int(_refunded_by_type.get(tower_type, 0))
	var remaining := spent - refunded
	if remaining <= 0:
		# 没有走过 debit 的塔（测试预放、作弊、或 P1 漏接适配器）不给钱。
		push_warning("BuildEconomyBridge.refund: 塔型 %s 没有可退的扣费记录" % tower_type)
		return false

	var amount := mini(Fee.get_refund_amount(StringName(tower_type)), remaining)
	if amount <= 0:
		return false

	# 先记账再打钱：即使发信号的过程中有人重入，也不会退第二次。
	if instance_id != 0:
		_refunded_towers[instance_id] = true
	_refunded_by_type[tower_type] = refunded + amount
	Fee.add_fee(amount, &"refund")
	return true


## 清空账本。开新一局时可选调用（不清也不会多退钱，只是账本变大）。
func reset_ledger() -> void:
	_spent_by_type.clear()
	_refunded_by_type.clear()
	_refunded_towers.clear()
	_card_built_by_type.clear()
	_card_built_slots.clear()


## 只读自查：{spent: {...}, refunded: {...}, towers: N}。给测试和排查用。
func get_ledger() -> Dictionary:
	return {
		"spent": _spent_by_type.duplicate(),
		"refunded": _refunded_by_type.duplicate(),
		"towers": _refunded_towers.size(),
	}


# ============================================================
# 参数读取（兼容 P1 的 TowerData / BattleTower 与测试用的 Dictionary）
# ============================================================

func _read_tower_type(source: Variant) -> String:
	if source == null:
		return ""
	if typeof(source) == TYPE_DICTIONARY:
		var dict: Dictionary = source
		if dict.has("kind"):
			return String(dict["kind"])
		if dict.has("tower_type"):
			return String(dict["tower_type"])
		if dict.has("data") and typeof(dict["data"]) == TYPE_DICTIONARY:
			return String((dict["data"] as Dictionary).get("kind", ""))
		return ""
	if typeof(source) == TYPE_OBJECT:
		var obj: Object = source
		if not is_instance_valid(obj):
			return ""
		var kind: Variant = obj.get("kind")
		if kind != null and String(kind) != "":
			return String(kind)
		var data: Variant = obj.get("data")
		if data != null and typeof(data) == TYPE_OBJECT:
			var inner: Variant = (data as Object).get("kind")
			if inner != null:
				return String(inner)
	return ""


func _read_int_property(source: Variant, property_name: String) -> int:
	if typeof(source) != TYPE_OBJECT:
		return 0
	var obj: Object = source
	if not is_instance_valid(obj):
		return 0
	var value: Variant = obj.get(property_name)
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return int(value)
	return 0


## 取实例 id。注意 Godot 4 的 ObjectID 是 63 位，可能是负数，
## 所以「无效」只能用 0 判断，不能用 > 0。
## 读塔位 id（P1 的 BattleTower 有 slot_id；测试对象没有就返回 -1）。
func _read_slot_id(source: Variant) -> int:
	if typeof(source) != TYPE_OBJECT:
		return -1
	var obj: Object = source
	if not is_instance_valid(obj):
		return -1
	var value: Variant = obj.get("slot_id")
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return int(value)
	return -1


func _instance_id_of(source: Variant) -> int:
	if typeof(source) != TYPE_OBJECT:
		return 0
	var obj: Object = source
	if not is_instance_valid(obj):
		return 0
	return obj.get_instance_id()



