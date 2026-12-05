extends Node
## 商店业务逻辑（autoload 名：Shop）—— 关间「代币」这一轨的唯一入口。
##
## 负责：陈列生成、买塔牌、买技能牌、出售技能牌、付费重置、两档全局升级、涨价。
## 不负责：面板外观与控件摆放（P3 做）。P3 只调用这里的方法，并监听 shop_offer_changed 重画。
##
## 铁律：这里只碰 GameState.tokens，一行都不碰 GameState.fee。

const SHOP_PATH := "res://data/shop/shop.json"
const WAVES_INDEX_PATH := "res://data/waves/index.json"
const ENEMIES_PATH := "res://data/enemies/enemies.json"
## 两档升级服务的 id（2026-12-03 起只有这一项：塔体强化）。
const UPGRADE_ID := &"tower"

var _config: Dictionary = {}
## 当前陈列：[{kind, card_id, price, sold, name, desc}]
var _offers: Array = []
var _reroll_count: int = 0
var _is_open: bool = false
## D6 降级开关：按《程序组分工方案》表 8，商店出阻塞性缺陷时依次裁掉挑战与重置。
## 只读配置，改 data/shop/shop.json 的 features 即可，不用改代码。
var _challenge_enabled: bool = true
var _reroll_enabled: bool = true


func _ready() -> void:
	_config = JsonConfig.load_dict(SHOP_PATH)
	_challenge_enabled = JsonConfig.get_bool(_config, "features/challenge_enabled", true)
	_reroll_enabled = JsonConfig.get_bool(_config, "features/reroll_enabled", true)


# ============================================================
# 开关与陈列
# ============================================================

## 商店开张。由商店场景的 _ready 调用（P3 的 scenes/shop/shop.tscn）。
func open_shop(station_index: int) -> void:
	_is_open = true
	if JsonConfig.get_bool(_config, "reroll/reset_per_station", true):
		_reroll_count = 0
	_generate_offers()
	SignalBus.shop_opened.emit(station_index)
	SignalBus.shop_offer_changed.emit(get_offers())


## 离开商店。P2 收到 shop_closed 后会推进到下一关（见 Settlement）。
func close_shop() -> void:
	if not _is_open:
		return
	_is_open = false
	SignalBus.shop_closed.emit()


func is_open() -> bool:
	return _is_open


func get_offers() -> Array:
	return _offers.duplicate(true)


## 当前重置价格：基础价 + 每次递增，次数越多越贵。
func get_reroll_cost() -> int:
	var base := JsonConfig.get_int(_config, "reroll/base_cost", 0)
	var step := JsonConfig.get_int(_config, "reroll/cost_step", 0)
	return base + step * _reroll_count


## 重置功能是否启用（D6 降级开关）。P3 用它决定画不画「重置」按钮。
func is_reroll_enabled() -> bool:
	return _reroll_enabled


## 挑战入口是否启用（D6 降级开关）。
func is_challenge_enabled() -> bool:
	return _challenge_enabled


## 卡牌实际售价 = 基础售价 × 涨价系数。
func get_price(card_id: StringName) -> int:
	var base := Cards.get_price(card_id)
	if base <= 0:
		return 0
	return JsonConfig.round_half_up(float(base) * _price_multiplier(GameState.station_index))


# ============================================================
# 购买
# ============================================================

func buy_tower_card(card_id: StringName) -> bool:
	return _buy_offer(card_id)


func buy_skill_card(card_id: StringName) -> bool:
	return _buy_offer(card_id)


func _buy_offer(card_id: StringName) -> bool:
	if not _is_open:
		SignalBus.purchase_failed.emit(&"shop_closed", 0, GameState.tokens)
		return false

	var index := _find_offer_index(card_id)
	if index == -1:
		SignalBus.purchase_failed.emit(&"not_offered", 0, GameState.tokens)
		return false

	var offer: Dictionary = _offers[index]
	if bool(offer.get("sold", false)):
		SignalBus.purchase_failed.emit(&"sold_out", int(offer.get("price", 0)), GameState.tokens)
		return false

	# 2026-12-03 策划口径：塔牌不过滤，允许重复购买。重复的塔牌只是再进一张牌，
	# 已解锁的塔型不会重复解锁（GameState.unlock_tower 幂等）。
	var price := int(offer.get("price", 0))
	if not _spend_tokens(price):
		SignalBus.purchase_failed.emit(&"insufficient_tokens", price, GameState.tokens)
		return false

	Cards.grant_card(card_id)
	offer["sold"] = true
	_offers[index] = offer
	SignalBus.shop_offer_changed.emit(get_offers())
	return true


## 出售手牌，返还基础售价的固定比例（比例在 data/shop/shop.json）。
## 2026-12-03 起塔牌是「免费放置券」而不是解锁凭证，卖掉它不会影响已解锁塔型，
## 所以塔牌也可以卖（返还 50%，低于买入价，不能倒卖）。
func sell_card(card_id: StringName) -> bool:
	if not _is_open:
		SignalBus.purchase_failed.emit(&"shop_closed", 0, GameState.tokens)
		return false
	var card := Cards.get_card(card_id)
	if card.is_empty():
		return false
	if not GameState.has_card(card_id):
		SignalBus.purchase_failed.emit(&"not_in_deck", 0, GameState.tokens)
		return false

	var ratio := JsonConfig.get_float(_config, "sell_refund_ratio", 0.5)
	var refund := JsonConfig.round_half_up(float(Cards.get_price(card_id)) * ratio)
	if not GameState.remove_card(card_id):
		return false
	if refund > 0:
		GameState.tokens += refund
		SignalBus.tokens_changed.emit(GameState.tokens)
	SignalBus.card_removed.emit(card_id, refund)
	return true


## 两档全局升级。tier 自动取"当前档位 + 1"，买满了就失败。
func buy_upgrade(upgrade_id: StringName) -> bool:
	if not _is_open:
		SignalBus.purchase_failed.emit(&"shop_closed", 0, GameState.tokens)
		return false
	var upgrade := _find_upgrade(upgrade_id)
	if upgrade.is_empty():
		SignalBus.purchase_failed.emit(&"unknown_upgrade", 0, GameState.tokens)
		return false

	var next_tier := GameState.get_upgrade_tier(upgrade_id) + 1
	var tier_data := _find_tier(upgrade, next_tier)
	if tier_data.is_empty():
		SignalBus.purchase_failed.emit(&"max_tier", 0, GameState.tokens)
		return false

	var price := int(tier_data.get("price", 0))
	if not _spend_tokens(price):
		SignalBus.purchase_failed.emit(&"insufficient_tokens", price, GameState.tokens)
		return false

	# 升级档位是"累计生效"：买第二档直接覆盖成第二档的效果，不叠加两次。
	GameState.set_upgrade(upgrade_id, next_tier)
	return true


# ============================================================
# 重置
# ============================================================

## 付费重置陈列。返回 false 表示代币不够、次数用尽或功能已被降级关闭。
func reroll() -> bool:
	if not _is_open:
		return false
	if not _reroll_enabled:
		SignalBus.purchase_failed.emit(&"feature_disabled", 0, GameState.tokens)
		return false
	var cost := get_reroll_cost()
	var max_rerolls := JsonConfig.get_int(_config, "reroll/max_rerolls", 0)
	if max_rerolls > 0 and _reroll_count >= max_rerolls:
		SignalBus.purchase_failed.emit(&"max_rerolls", cost, GameState.tokens)
		return false
	if not _spend_tokens(cost):
		SignalBus.purchase_failed.emit(&"insufficient_tokens", cost, GameState.tokens)
		return false

	_reroll_count += 1
	_generate_offers()
	SignalBus.shop_offer_changed.emit(get_offers())
	return true


## 「查看挑战」= 免费查看下一关的敌方信息（主策划 2026-12-03：挑战就是下一波的怪物信息）。
## 数据从 data/waves 汇总；文件缺失时返回 available=false，P3 显示占位文案即可。
func get_challenge_info() -> Dictionary:
	if not _challenge_enabled:
		return {}
	var result := {
		"available": false,
		"title": "挑战：下一关敌情",
		"waves": [],
		"enemy_names": _enemy_names(),
		"note": "",
	}
	var next_station := GameState.station_index + 1
	if next_station >= GameState.total_stations:
		result["note"] = "已是最后一关，没有下一波敌情"
		result["view_only"] = true
		return result
	var index_path := _wave_index_path(next_station)
	if not FileAccess.file_exists(index_path):
		result["note"] = "波次数据未就绪（%s）" % index_path
		result["view_only"] = true
		return result
	var index := JsonConfig.load_dict(index_path)
	if index.is_empty():
		result["note"] = "波次数据未就绪（%s）" % index_path
		result["view_only"] = true
		return result
	for raw_name in JsonConfig.get_array(index, "waves"):
		var file_name := String(raw_name)
		var path := "res://data/waves/" + file_name
		if not FileAccess.file_exists(path):
			continue
		var wave := JsonConfig.load_dict(path)
		var counts: Dictionary = {}
		var total := 0
		for spawn in JsonConfig.get_array(wave, "spawns"):
			if typeof(spawn) != TYPE_DICTIONARY:
				continue
			var enemy_id := String(spawn.get("enemy_id", ""))
			var count := int(spawn.get("count", 0))
			if enemy_id.is_empty() or count <= 0:
				continue
			counts[enemy_id] = int(counts.get(enemy_id, 0)) + count
			total += count
		result["waves"].append({"file": file_name, "enemies": counts, "total": total})
	result["available"] = not (result["waves"] as Array).is_empty()
	if result["available"]:
		result["note"] = _challenge_summary(result["waves"], result["enemy_names"])
	else:
		result["note"] = "波次文件还没提交（P1 数据未就绪）"
	# P3 的挑战面板目前只读 note；给个 view_only 兼容旧字段。
	result["view_only"] = true
	return result


## 每关一份波次索引：0 → index.json，1 → index_level2.json，2 → index_level3.json。
func _wave_index_path(station_index: int) -> String:
	match station_index:
		0:
			return "res://data/waves/index.json"
		1:
			return "res://data/waves/index_level2.json"
		2:
			return "res://data/waves/index_level3.json"
		3:
			# L4 砍掉、保留 L5 Boss；Boss 关的波次索引等 P1 交付后再补文件。
			return "res://data/waves/index_level5.json"
	return "res://data/waves/index.json"


## 把汇总后的波次构成拼成人话，直接给 P3 的挑战面板显示（不需要 P3 再解析）。
func _challenge_summary(waves: Array, names: Dictionary) -> String:
	var lines: Array[String] = ["下一关敌情"]
	for i in waves.size():
		var wave: Dictionary = waves[i]
		var enemies: Dictionary = wave.get("enemies", {})
		var parts: Array[String] = []
		for enemy_id in enemies.keys():
			var display := String(names.get(String(enemy_id), String(enemy_id)))
			parts.append("%s×%d" % [display, int(enemies[enemy_id])])
		lines.append("第 %d 波：%s" % [i + 1, "、".join(parts)])
	return "\n".join(lines)


## 敌人 id → 显示名，给挑战面板用。
func _enemy_names() -> Dictionary:
	var names: Dictionary = {}
	for entry in JsonConfig.get_array(JsonConfig.load_dict(ENEMIES_PATH), "enemies"):
		if typeof(entry) == TYPE_DICTIONARY:
			names[String(entry.get("id", ""))] = String(entry.get("name", ""))
	return names


## 两档塔体强化对**全部塔**的倍率。未购买返回全 1.0。
## P1 算塔属性时用这个字典：
##   var m := Shop.get_tower_upgrade_multipliers()
##   attack = base_attack * m.attack
##   max_hp = base_hp * m.hp
##   interval = base_interval / m.attack_speed   # 攻速倍率乘在频率上
## 注意这是全局增益，不是逐塔升级。第二档覆盖第一档（1.3，不叠乘）。
func get_tower_upgrade_multipliers() -> Dictionary:
	var result := {"attack": 1.0, "hp": 1.0, "attack_speed": 1.0}
	var tier := GameState.get_upgrade_tier(UPGRADE_ID)
	if tier <= 0:
		return result
	var tier_data := _find_tier(_find_upgrade(UPGRADE_ID), tier)
	if tier_data.is_empty():
		return result
	var effects: Dictionary = tier_data.get("effects", {})
	result["attack"] = float(effects.get("tower_attack_multiplier", 1.0))
	result["hp"] = float(effects.get("tower_hp_multiplier", 1.0))
	result["attack_speed"] = float(effects.get("tower_attack_speed_multiplier", 1.0))
	return result


## 旧接口保留：只要攻击倍率的地方（战斗飘字、面板）继续用。
func get_attack_multiplier() -> float:
	return float(get_tower_upgrade_multipliers()["attack"])


## 产能强化已在 2026-12-03 按策划口径删除（升级改为塔体强化）。
## 保留这个方法是为了不改 Fee 的调用点，恒定返回 1.0。
func get_income_multiplier() -> float:
	return 1.0



# ============================================================
# 给界面的展示数据（P3 直接渲染，不要自己解析 data/）
# ============================================================

## 陈列槽位的展示数据。affordable 已经把「买不买得起」算好，P3 据此置灰即可。
## 每项：{kind, card_id, name, desc, price, sold, affordable, card}
func get_offer_view_models() -> Array:
	var views: Array = []
	for offer in _offers:
		var card_id := StringName(String(offer.get("card_id", "")))
		var price := int(offer.get("price", 0))
		var sold := bool(offer.get("sold", false))
		views.append({
			"kind": String(offer.get("kind", "")),
			"card_id": card_id,
			"name": String(offer.get("name", "")),
			"desc": String(offer.get("desc", "")),
			"price": price,
			"sold": sold,
			"affordable": (not sold) and GameState.tokens >= price,
			"card": Cards.get_card_view(card_id),
		})
	return views


## 两档升级服务的展示数据。每项给出「当前档」与「下一档」，买满时 next_tier 为 0。
## 每项：{id, name, current_tier, max_tier, next_tier, next_price, next_desc, maxed, affordable}
func get_upgrade_view_models() -> Array:
	var views: Array = []
	for entry in JsonConfig.get_array(_config, "upgrades"):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var upgrade: Dictionary = entry
		var upgrade_id := StringName(String(upgrade.get("id", "")))
		var tiers: Array = upgrade.get("tiers", [])
		var max_tier := tiers.size()
		var current := GameState.get_upgrade_tier(upgrade_id)
		var next_tier := current + 1
		var next_price := 0
		var next_desc := "已满级"
		if next_tier <= max_tier:
			var tier_data := _find_tier(upgrade, next_tier)
			next_price = int(tier_data.get("price", 0))
			next_desc = String(tier_data.get("desc", ""))
		views.append({
			"id": upgrade_id,
			"name": String(upgrade.get("name", "")),
			"current_tier": current,
			"max_tier": max_tier,
			"next_tier": next_tier if next_tier <= max_tier else 0,
			"next_price": next_price,
			"next_desc": next_desc,
			"maxed": next_tier > max_tier,
			"affordable": next_tier <= max_tier and GameState.tokens >= next_price,
		})
	return views


## 当前可以出售的牌（技能牌 + 塔牌）。塔牌是免费放置券，卖掉不影响已解锁塔型。
## 每项：{card_id, name, refund, card}
func get_sellable_cards() -> Array:
	var ratio := JsonConfig.get_float(_config, "sell_refund_ratio", 0.5)
	var views: Array = []
	for card_id in GameState.deck:
		var card := Cards.get_card(card_id)
		if card.is_empty():
			continue
		views.append({
			"card_id": card_id,
			"name": Cards.get_display_name(card_id),
			"refund": JsonConfig.round_half_up(float(Cards.get_price(card_id)) * ratio),
			"card": Cards.get_card_view(card_id),
		})
	return views


## 商店面板一次刷新要的全部数据。P3 调这一个方法就够，不用分别取。
func get_panel_state() -> Dictionary:
	return {
		"open": _is_open,
		"station_index": GameState.station_index,
		"tokens": GameState.tokens,
		"offers": get_offer_view_models(),
		"upgrades": get_upgrade_view_models(),
		"sellable": get_sellable_cards(),
		"reroll_cost": get_reroll_cost(),
		"can_reroll": _is_open and _reroll_enabled and GameState.tokens >= get_reroll_cost(),
		"challenge": get_challenge_info(),
		"challenge_enabled": _challenge_enabled,
		"reroll_enabled": _reroll_enabled,
	}


# ============================================================
# 内部
# ============================================================

func _generate_offers() -> void:
	_offers.clear()

	var slots := JsonConfig.get_dict(_config, "slots")
	var tower_slots := JsonConfig.get_int(slots, "tower_cards", 0)
	var skill_slots := JsonConfig.get_int(slots, "skill_cards", 0)

	# 塔牌：从全部塔牌里纯随机抽（2026-12-03 策划口径），不按「已解锁」过滤。
	# tower_duplicates=true 时允许同一张塔牌占多个槽位；false 时按不重复抽。
	var tower_pool: Array = Cards.get_ids_of_kind("tower")
	var tower_mode := JsonConfig.get_string(_config, "offer_rules/tower_cards", "random")
	if not tower_pool.is_empty():
		if tower_mode == "all_available":
			for i in mini(tower_slots, tower_pool.size()):
				_offers.append(_make_offer(tower_pool[i], "tower"))
		elif JsonConfig.get_bool(_config, "offer_rules/tower_duplicates", true):
			for i in tower_slots:
				_offers.append(_make_offer(tower_pool[randi_range(0, tower_pool.size() - 1)], "tower"))
		else:
			_shuffle(tower_pool)
			for i in mini(tower_slots, tower_pool.size()):
				_offers.append(_make_offer(tower_pool[i], "tower"))

	# 技能牌：从六张里随机取，不重复。
	var pool := Cards.get_all_skill_card_ids()
	_shuffle(pool)
	for i in mini(skill_slots, pool.size()):
		_offers.append(_make_offer(pool[i], "skill"))


func _make_offer(card_id: StringName, kind: String) -> Dictionary:
	var card := Cards.get_card(card_id)
	return {
		"kind": kind,
		"card_id": card_id,
		"name": Cards.get_display_name(card_id),
		"desc": String(card.get("desc", card.get("_detail", ""))),
		"price": get_price(card_id),
		"sold": false,
	}


## 找这张牌第一个「还没卖出去」的槽位。塔牌槽允许重复，所以同一种牌可能占多个槽，
## 不能直接返回第一个匹配项，否则第二个重复槽永远买不到。
func _find_offer_index(card_id: StringName) -> int:
	var fallback := -1
	for i in _offers.size():
		var offer: Dictionary = _offers[i]
		if StringName(String(offer.get("card_id", ""))) != card_id:
			continue
		if not bool(offer.get("sold", false)):
			return i
		if fallback == -1:
			fallback = i
	return fallback


func _spend_tokens(amount: int) -> bool:
	if amount <= 0:
		return true
	if GameState.tokens < amount:
		return false
	GameState.tokens -= amount
	SignalBus.tokens_changed.emit(GameState.tokens)
	return true


## 涨价系数：从 data/shop/shop.json 的 price_inflation 读。
## 第二大关起每多一关乘一次，封顶 max_multiplier。
func _price_multiplier(station_index: int) -> float:
	var start := JsonConfig.get_int(_config, "price_inflation/start_station", 1)
	var step := JsonConfig.get_float(_config, "price_inflation/step_per_station", 0.0)
	var cap := JsonConfig.get_float(_config, "price_inflation/max_multiplier", 1.0)
	if station_index < start or step <= 0.0:
		return 1.0
	var multiplier := 1.0 + step * float(station_index - start + 1)
	return minf(multiplier, cap)


func _find_upgrade(upgrade_id: StringName) -> Dictionary:
	for entry in JsonConfig.get_array(_config, "upgrades"):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var upgrade: Dictionary = entry
		if StringName(String(upgrade.get("id", ""))) == upgrade_id:
			return upgrade
	return {}


func _find_tier(upgrade: Dictionary, tier: int) -> Dictionary:
	for entry in upgrade.get("tiers", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var tier_data: Dictionary = entry
		if int(tier_data.get("tier", 0)) == tier:
			return tier_data
	return {}


## 打乱数组。用 Fisher-Yates，避免依赖全局随机数的实现细节。
func _shuffle(items: Array) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := randi_range(0, i)
		var tmp: Variant = items[i]
		items[i] = items[j]
		items[j] = tmp








