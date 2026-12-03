extends RefCounted
## P1 战斗事实流（CombatEvents）→ 全队信号总线（SignalBus）的适配器。
##
## 背景：P1 的 scripts/data/combat_events.gd 里有一个 forward_fact 回调，注释原文
## 「接入全队时由 P2 提供适配回调再转发正式信号」。没有它，P1 打出的 tower_built /
## enemy_killed / base_lost / 波次与胜负事实都到不了 P2 的结算和 P3 的界面。
##
## 本文件只做「翻译 + 查表」，不改 P1 的任何状态：
##   - 敌人 id：P1 传的是节点名（"敌人7"），信号要 int，这里取出末尾数字；
##   - 击杀奖励：按 kind 查 data/enemies/enemies.json 的 reward_fee
##     （A 50 / B 45 / C 65，2026-12-03 策划口径「按敌人强度决定」）；
##   - 波次：P1 从 1 开始数，SignalBus 与 HUD 约定从 0 开始，这里减 1；
##   - 胜负：P1 的事实里只有波数，关号以 GameState.station_index 为准。
##
## 用法（P1 在战斗场景 _ready 里，拿到 CombatEvents 之后）：
##   const CombatFactsBridge := preload("res://scripts/economy/combat_facts_bridge.gd")
##   CombatFactsBridge.attach(battle_events)

const SELF_PATH := "res://scripts/economy/combat_facts_bridge.gd"

## 已经警告过的未知事件，避免每帧刷屏。
var _warned_events: Dictionary = {}


## 把本适配器挂到 P1 的 CombatEvents 资源上，返回适配器实例。
## 注意：返回值要留个引用，否则 RefCounted 被回收后 Callable 会失效。
static func attach(events: Object) -> RefCounted:
	if events == null:
		push_error("CombatFactsBridge.attach: CombatEvents 为空，跳过事实转发")
		return null
	var bridge: RefCounted = (load(SELF_PATH) as GDScript).new()
	events.set("forward_fact", Callable(bridge, "forward_fact"))
	var attached: Variant = events.get("forward_fact")
	if not (attached is Callable) or not (attached as Callable).is_valid():
		push_error("CombatFactsBridge.attach: CombatEvents 没有 forward_fact 槽，P1 的接口变了？")
		return null
	return bridge


## P1 每打出一条事实就会调这里。
## 不认识的名称只警告一次：新增事实类型时不会把整局刷满输出。
func forward_fact(event_name: StringName, facts: Dictionary) -> void:
	match String(event_name):
		"enemy_killed":
			_forward_enemy_killed(facts)
		"tower_built":
			_forward_tower_built(facts)
		"tower_sold":
			_forward_tower_sold(facts)
		"base_lost":
			_forward_base_lost(facts)
		"base_destroyed":
			SignalBus.base_destroyed.emit(_digits_to_int(facts.get("base_id")), int(facts.get("points_lost", 3)))
		"wave_started":
			_forward_wave_started(facts)
		"station_cleared":
			SignalBus.station_cleared.emit(GameState.station_index)
		"station_failed":
			SignalBus.station_failed.emit(GameState.station_index)
		_:
			if not _warned_events.has(String(event_name)):
				_warned_events[String(event_name)] = true
				push_warning("CombatFactsBridge: 未映射的事实 %s（已忽略，后续不再提示）" % event_name)


func _forward_enemy_killed(facts: Dictionary) -> void:
	var kind := StringName(String(facts.get("kind", "")))
	if kind == &"":
		push_warning("CombatFactsBridge: enemy_killed 缺少 kind，按默认奖励兜底")
	var enemy_id := _digits_to_int(facts.get("enemy_id"))
	var reward := Fee.get_kill_reward_for(kind)
	SignalBus.enemy_killed.emit(enemy_id, reward)


func _forward_tower_built(facts: Dictionary) -> void:
	var slot_id := _digits_to_int(facts.get("slot_id"))
	var tower_type := StringName(String(facts.get("kind", "")))
	SignalBus.tower_built.emit(slot_id, tower_type)


func _forward_tower_sold(facts: Dictionary) -> void:
	# 退款金额由 BuildEconomyBridge 在 refund 回调里加进费用并发 fee_gained(&"refund")，
	# 这条信号只用于界面显示，金额传 0，避免被当成第二笔收入。
	var slot_id := _digits_to_int(facts.get("slot_id"))
	SignalBus.tower_sold.emit(slot_id, 0)


func _forward_base_lost(facts: Dictionary) -> void:
	SignalBus.base_lost.emit(_digits_to_int(facts.get("base_id")))


func _forward_wave_started(facts: Dictionary) -> void:
	# P1 从 1 开始数波次；SignalBus / HUD 约定从 0 开始（HUD 里 WAVE_IS_ZERO_BASED）。
	var wave_one_based := int(facts.get("wave", 1))
	SignalBus.wave_started.emit(maxi(wave_one_based - 1, 0))


# ============================================================
# 工具
# ============================================================

## P1 的 id 有时是数字、有时是节点名（"敌人7" / "基地1" / "塔3"）。
## 数字直接用；字符串取末尾连续数字；取不到返回 0（0 表示「没有可用 id」，P2 会跳过去重）。
func _digits_to_int(value: Variant) -> int:
	match typeof(value):
		TYPE_INT:
			return int(value)
		TYPE_FLOAT:
			return int(value)
		TYPE_STRING:
			var text := String(value)
			var digits := ""
			for i in range(text.length() - 1, -1, -1):
				var ch := text.substr(i, 1)
				if ch >= "0" and ch <= "9":
					digits = ch + digits
				else:
					break
			return digits.to_int() if not digits.is_empty() else 0
	return 0

