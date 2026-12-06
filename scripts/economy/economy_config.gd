extends RefCounted
## 经济配置的校验层（P2）。启动时由 Settlement 调用，测试里也可单独调用。
##
## 为什么要有这一层：数值现在全部在 data/ 里，改错一个键名或把比例写成 1.5，
## 运行时不一定会立刻报错（JsonConfig 会回退到默认值），最后表现成「商店白送」
## 或者「结算不给钱」，很难查。这里在启动时就按 schema 逐条校验，把问题一次报全。
##
## 只做校验与上限注入，不改业务逻辑；校验失败不阻断游戏（配置坏了也要能开起来），
## 但会把每一条错误打到 Godot 的输出面板和日志里。
##
## 用法：
##   var report := EconomyConfig.check()
##   if report.errors.size() > 0: ...
##   EconomyConfig.apply_limits()   # 把 max_fee / max_tokens 写进 GameState

const ECONOMY_PATH := "res://data/economy.json"
const SHOP_PATH := "res://data/shop/shop.json"
const CARDS_PATH := "res://data/cards/cards.json"
const TOWERS_PATH := "res://data/towers/towers.json"
const ENEMIES_PATH := "res://data/enemies/enemies.json"
const KillReward := preload("res://scripts/economy/kill_reward.gd")
const DECKS_PATH := "res://data/start_decks/index.json"
const WAVES_INDEX_PATH := "res://data/waves/index.json"

## 配置缺失时的保守上限，避免 GameState 完全失去保护。正常值在 data/economy.json。
const FALLBACK_FEE_CAP := 9999
const FALLBACK_TOKENS_CAP := 99999

## 已知的升级效果类型。加新类型时这里和 shop.gd / Fee 的读取处一起改。
const KNOWN_UPGRADE_EFFECTS := ["tower_attack_multiplier", "tower_hp_multiplier", "tower_attack_speed_multiplier"]


## 把 data/economy.json 的硬上限写进 GameState。调用一次即可。
static func apply_limits() -> void:
	var economy := JsonConfig.load_dict(ECONOMY_PATH)
	GameState.fee_cap = maxi(JsonConfig.get_int(economy, "fee/max_fee", FALLBACK_FEE_CAP), 1)
	GameState.tokens_cap = maxi(JsonConfig.get_int(economy, "tokens/max_tokens", FALLBACK_TOKENS_CAP), 1)


## 跑一遍全部校验，返回 {errors: Array[String], warnings: Array[String]}。
static func check() -> Dictionary:
	var errors: Array[String] = []
	var warnings: Array[String] = []

	var economy := JsonConfig.load_dict(ECONOMY_PATH)
	var shop := JsonConfig.load_dict(SHOP_PATH)
	var cards := JsonConfig.load_dict(CARDS_PATH)
	var towers := JsonConfig.load_dict(TOWERS_PATH)
	var decks := JsonConfig.load_dict(DECKS_PATH)
	var enemies := JsonConfig.load_dict(ENEMIES_PATH)

	if economy.is_empty():
		errors.append("economy.json 读不到或不是合法 JSON")
	if shop.is_empty():
		errors.append("shop.json 读不到或不是合法 JSON")
	if cards.is_empty():
		errors.append("cards.json 读不到或不是合法 JSON")
	if towers.is_empty():
		errors.append("towers.json 读不到或不是合法 JSON")

	_check_fee(economy, errors, warnings)
	_check_settlement(economy, errors, warnings)
	_check_stations(economy, errors, warnings)
	_check_tokens(economy, errors, warnings)

	if not shop.is_empty():
		_check_shop(shop, errors, warnings)

	var tower_ids := _tower_ids(towers)
	if not towers.is_empty():
		_check_towers(towers, errors, warnings)
		_check_cards(cards, tower_ids, errors, warnings)
		_check_decks(decks, cards, tower_ids, errors, warnings)

	_check_enemies(enemies, economy, errors, warnings)
	_check_waves(warnings)

	return {"errors": errors, "warnings": warnings}


## 跑校验并把结果写进 Godot 输出。返回错误条数，测试里用它断言 0。
static func report() -> int:
	var result := check()
	for message in result["errors"]:
		push_error("EconomyConfig: " + String(message))
	for message in result["warnings"]:
		push_warning("EconomyConfig: " + String(message))
	return (result["errors"] as Array).size()


# ============================================================
# 逐块校验
# ============================================================

static func _check_fee(economy: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	var initial := JsonConfig.get_int(economy, "fee/initial_fee", -1)
	if initial < 0:
		errors.append("fee.initial_fee 缺失或不是整数")
	elif initial > 1000:
		warnings.append("fee.initial_fee=%d 偏大（正常 ≤ 300），确认是否手滑" % initial)

	var max_fee := JsonConfig.get_int(economy, "fee/max_fee", 0)
	if max_fee <= 0:
		errors.append("fee.max_fee 必须为正数，否则费用会被立即截断")
	elif max_fee < initial:
		errors.append("fee.max_fee(%d) 小于 fee.initial_fee(%d)，开局费用会被截断" % [max_fee, initial])

	var kill := JsonConfig.get_int(economy, "fee/kill_reward_default", -1)
	if kill < 0:
		errors.append("fee.kill_reward_default 缺失或为负")

	var ratio := JsonConfig.get_float(economy, "fee/sell_refund_ratio", -1.0)
	if ratio < 0.0 or ratio > 1.0:
		errors.append("fee.sell_refund_ratio 必须在 [0,1] 内，当前 %.3f" % ratio)

	var cap := JsonConfig.get_float(economy, "fee/sell_refund_cap_ratio", -1.0)
	if cap < 0.0 or cap > 1.0:
		errors.append("fee.sell_refund_cap_ratio 必须在 [0,1] 内，当前 %.3f" % cap)
	elif ratio > cap:
		errors.append("fee.sell_refund_ratio(%.2f) 大于上限比例(%.2f)，退款会被截断" % [ratio, cap])

	var refund_fee := JsonConfig.get_int(economy, "fee/sell_refund_fee", -1)
	if refund_fee < 0:
		errors.append("fee.sell_refund_fee 不能为负")

	var enabled := JsonConfig.get_bool(economy, "fee/passive_income/enabled", false)
	var amount := JsonConfig.get_int(economy, "fee/passive_income/amount", 0)
	var interval := JsonConfig.get_float(economy, "fee/passive_income/interval", 0.0)
	var max_ticks := JsonConfig.get_int(economy, "fee/passive_income/max_ticks", -1)
	if enabled:
		if amount <= 0:
			errors.append("产费已开启，但 fee.passive_income.amount 必须为正")
		if interval <= 0.0:
			errors.append("产费已开启，但 fee.passive_income.interval 必须为正")
		if max_ticks <= 0:
			errors.append("产费已开启，但 fee.passive_income.max_ticks 必须为正（否则可无限刷费）")


static func _check_settlement(economy: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	var bonus := JsonConfig.get_int(economy, "settlement/clear_base_bonus", -1)
	if bonus < 0:
		errors.append("settlement.clear_base_bonus 缺失或为负")

	var per_point := JsonConfig.get_float(economy, "settlement/tokens_per_base_point", -1.0)
	if per_point < 0.0:
		errors.append("settlement.tokens_per_base_point 缺失或为负")

	var fail_bonus := JsonConfig.get_int(economy, "settlement/fail_bonus", -1)
	if fail_bonus < 0:
		errors.append("settlement.fail_bonus 不能为负（失败不结算代币）")

	var cap := JsonConfig.get_int(economy, "settlement/max_tokens_per_station", 0)
	if cap <= 0:
		errors.append("settlement.max_tokens_per_station 必须为正，否则单关结算会被清零")
	elif bonus >= cap:
		warnings.append("settlement.clear_base_bonus(%d) 已接近或超过单关上限(%d)" % [bonus, cap])


static func _check_stations(economy: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	var stations := JsonConfig.get_array(economy, "stations")
	if stations.is_empty():
		errors.append("stations 不能为空")
		return

	var total := stations.size()
	var per_base := JsonConfig.get_int(economy, "base_points_per_base", 0)
	var lost_deduction := JsonConfig.get_int(economy, "base_lost_deduction", 1)
	if lost_deduction < 1 or (per_base > 0 and lost_deduction > per_base):
		errors.append("base_lost_deduction=%d 必须在 [1, base_points_per_base=%d] 内" % [lost_deduction, per_base])
	for i in stations.size():
		var entry: Variant = stations[i]
		if typeof(entry) != TYPE_DICTIONARY:
			errors.append("stations[%d] 不是对象" % i)
			continue
		var station: Dictionary = entry
		if int(station.get("index", -1)) != i:
			errors.append("stations[%d].index 必须是 %d（数组顺序与 index 必须一致）" % [i, i])
		if int(station.get("base_points", 0)) <= 0:
			errors.append("stations[%d].base_points 必须为正" % i)
		elif per_base > 0:
			var expected_points := per_base * maxi(int(station.get("base_count", 1)), 1)
			if int(station.get("base_points", 0)) != expected_points:
				errors.append("stations[%d].base_points=%d 与「每基地 %d 点 × %d 个基地 = %d」不符" % [
					i, int(station.get("base_points", 0)), per_base, int(station.get("base_count", 1)), expected_points,
				])
		if int(station.get("planning_kills", 0)) < 0:
			errors.append("stations[%d].planning_kills 不能为负" % i)
		if float(station.get("planning_duration", 0.0)) <= 0.0:
			warnings.append("stations[%d].planning_duration 缺失，模拟会拿不到时长" % i)

	# 代币产出随关数增长，但不应超过商店价格的承受范围。
	var bonus := JsonConfig.get_int(economy, "settlement/clear_base_bonus", 0)
	var per_point := JsonConfig.get_float(economy, "settlement/tokens_per_base_point", 0.0)
	var first := bonus + float(stations[0].get("base_points", 0)) * per_point
	var last := bonus + float(stations[total - 1].get("base_points", 0)) * per_point
	if first > 0.0 and last / first > 2.0:
		warnings.append("首尾关代币产出比 %.2f 偏大，商店涨价可能跟不上" % (last / first))


static func _check_tokens(economy: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	var cap := JsonConfig.get_int(economy, "tokens/max_tokens", 0)
	if cap <= 0:
		errors.append("tokens.max_tokens 必须为正")
	elif cap < 1000:
		warnings.append("tokens.max_tokens=%d 偏小，正常一局总产出约 600" % cap)


static func _check_shop(shop: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	var tower_slots := JsonConfig.get_int(shop, "slots/tower_cards", 0)
	var skill_slots := JsonConfig.get_int(shop, "slots/skill_cards", 0)
	if tower_slots <= 0 or skill_slots <= 0:
		errors.append("shop.slots 的塔牌槽与技能牌槽都必须为正")

	var base := JsonConfig.get_int(shop, "reroll/base_cost", -1)
	var step := JsonConfig.get_int(shop, "reroll/cost_step", -1)
	var max_rerolls := JsonConfig.get_int(shop, "reroll/max_rerolls", -1)
	if base < 0 or step < 0:
		errors.append("shop.reroll.base_cost / cost_step 不能为负")
	if max_rerolls < 0:
		errors.append("shop.reroll.max_rerolls 不能为负（0 表示不限）")

	var ratio := JsonConfig.get_float(shop, "sell_refund_ratio", -1.0)
	if ratio < 0.0 or ratio > 1.0:
		errors.append("shop.sell_refund_ratio 必须在 [0,1] 内")
	elif ratio >= 1.0:
		warnings.append("shop.sell_refund_ratio=1 时可以原价卖出，存在倒卖套利")

	var step_inflation := JsonConfig.get_float(shop, "price_inflation/step_per_station", -1.0)
	var cap_inflation := JsonConfig.get_float(shop, "price_inflation/max_multiplier", 0.0)
	if step_inflation < 0.0:
		errors.append("shop.price_inflation.step_per_station 不能为负")
	if cap_inflation < 1.0:
		errors.append("shop.price_inflation.max_multiplier 不能小于 1（会变成全场打折）")

	var upgrades := JsonConfig.get_array(shop, "upgrades")
	if upgrades.size() > 1:
		warnings.append("shop.upgrades 现有 %d 项；主策划 2026-12-03 口径是「一项塔体强化、两档」，多出来的项请确认" % upgrades.size())
	var seen_ids: Array[String] = []
	for entry in upgrades:
		if typeof(entry) != TYPE_DICTIONARY:
			errors.append("shop.upgrades 里有非对象项")
			continue
		var upgrade: Dictionary = entry
		var upgrade_id := String(upgrade.get("id", ""))
		if upgrade_id.is_empty():
			errors.append("shop.upgrades 里有一项没有 id")
		elif seen_ids.has(upgrade_id):
			errors.append("shop.upgrades 的 id 重复：%s" % upgrade_id)
		seen_ids.append(upgrade_id)

		var tiers: Array = upgrade.get("tiers", [])
		if tiers.size() != 2:
			warnings.append("升级 %s 有 %d 档，主策划要求正好两档" % [upgrade_id, tiers.size()])
		var last_price := -1
		var previous_gain := 0.0
		for j in tiers.size():
			if typeof(tiers[j]) != TYPE_DICTIONARY:
				errors.append("升级 %s 的第 %d 档不是对象" % [upgrade_id, j + 1])
				continue
			var tier: Dictionary = tiers[j]
			if int(tier.get("tier", 0)) != j + 1:
				errors.append("升级 %s 的档位编号必须从 1 连续递增" % upgrade_id)
			var price := int(tier.get("price", -1))
			if price <= 0:
				errors.append("升级 %s 第 %d 档价格必须为正" % [upgrade_id, j + 1])
			elif last_price >= 0 and price <= last_price:
				errors.append("升级 %s 第 %d 档没比上一档贵（%d ≤ %d），不符合「第二档更贵」" % [upgrade_id, j + 1, price, last_price])

			var effects: Dictionary = tier.get("effects", {})
			if effects.is_empty():
				errors.append("升级 %s 第 %d 档缺少 effects（塔攻击/生命/攻速倍率）" % [upgrade_id, j + 1])
			for effect_type in effects.keys():
				if not KNOWN_UPGRADE_EFFECTS.has(String(effect_type)):
					errors.append("升级 %s 第 %d 档的效果类型未知：%s" % [upgrade_id, j + 1, effect_type])
					continue
				var value := float(effects[effect_type])
				if value <= 1.0 or value > 3.0:
					warnings.append("升级 %s 第 %d 档 %s 倍率 %.2f 不在 (1,3] 内，确认是否手滑" % [upgrade_id, j + 1, effect_type, value])
				if j == 0:
					previous_gain = maxf(previous_gain, value - 1.0)
			if j == 1 and last_price > 0 and previous_gain > 0.0:
				var gain := 0.0
				for effect_type in effects.keys():
					gain = maxf(gain, float(effects[effect_type]) - 1.0 - previous_gain)
				var tier1_gain_per_token := previous_gain / float(maxi(last_price, 1))
				var tier2_gain_per_token := gain / float(maxi(price - last_price, 1))
				if tier2_gain_per_token < tier1_gain_per_token:
					warnings.append("升级 %s 第二档每代币收益低于第一档（%.2f vs %.2f），与「第二档更划算」不符" % [upgrade_id, tier2_gain_per_token, tier1_gain_per_token])
			last_price = price

	if not shop.has("features"):
		warnings.append("shop.features 缺失，D6 降级开关不可用")


static func _check_towers(towers: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	var list := JsonConfig.get_array(towers, "towers")
	if list.size() != 4:
		warnings.append("towers 现有 %d 种，应为 A/B/C/D 四种" % list.size())
	for entry in list:
		if typeof(entry) != TYPE_DICTIONARY:
			errors.append("towers 里有非对象项")
			continue
		var tower: Dictionary = entry
		var tower_id := String(tower.get("id", ""))
		if not ["A", "B", "C", "D"].has(tower_id):
			warnings.append("未知塔型 %s（应为 A/B/C/D）" % tower_id)
		if int(tower.get("cost", 0)) <= 0:
			errors.append("塔 %s 的 cost 必须为正" % tower_id)
		if float(tower.get("hp", 0.0)) <= 0.0:
			errors.append("塔 %s 的 hp 必须为正" % tower_id)


static func _check_cards(cards: Dictionary, tower_ids: Array[String], errors: Array[String], warnings: Array[String]) -> void:
	var seen: Array[String] = []
	for kind_key in ["tower_cards", "skill_cards"]:
		var list := JsonConfig.get_array(cards, kind_key)
		if list.is_empty():
			warnings.append("cards.%s 为空" % kind_key)
		for entry in list:
			if typeof(entry) != TYPE_DICTIONARY:
				errors.append("cards.%s 里有非对象项" % kind_key)
				continue
			var card: Dictionary = entry
			var card_id := String(card.get("id", ""))
			if card_id.is_empty():
				errors.append("cards.%s 里有一张牌没有 id" % kind_key)
				continue
			if seen.has(card_id):
				errors.append("card id 重复：%s" % card_id)
			seen.append(card_id)
			if int(card.get("price", -1)) < 0:
				errors.append("卡牌 %s 的 price 不能为负" % card_id)
			if String(card.get("kind", "")) == "tower":
				var tower_type := String(card.get("tower_type", ""))
				if not tower_ids.has(tower_type):
					errors.append("塔牌 %s 指向不存在的塔型 %s" % [card_id, tower_type])
			if String(card.get("kind", "")).ends_with("_skill"):
				if float(card.get("duration", 0.0)) < 0.0:
					errors.append("技能牌 %s 的 duration 不能为负" % card_id)


static func _check_decks(decks: Dictionary, cards: Dictionary, tower_ids: Array[String], errors: Array[String], warnings: Array[String]) -> void:
	var known: Array[String] = []
	for kind_key in ["tower_cards", "skill_cards"]:
		for entry in JsonConfig.get_array(cards, kind_key):
			if typeof(entry) == TYPE_DICTIONARY:
				known.append(String(entry.get("id", "")))

	var deck_list := JsonConfig.get_array(decks, "decks")
	if deck_list.size() != 3:
		warnings.append("起始牌组 %d 套，策划案写的是塔组/技能组/混合组三套" % deck_list.size())
	var seen_ids: Array[String] = []
	for entry in deck_list:
		if typeof(entry) != TYPE_DICTIONARY:
			errors.append("decks 里有非对象项")
			continue
		var deck: Dictionary = entry
		var deck_id := String(deck.get("id", ""))
		if deck_id.is_empty():
			errors.append("起始牌组缺少 id")
			continue
		if seen_ids.has(deck_id):
			errors.append("起始牌组 id 重复：%s" % deck_id)
		seen_ids.append(deck_id)
		for raw_id in deck.get("cards", []):
			var card_id := String(raw_id)
			if not known.has(card_id):
				errors.append("起始牌组 %s 引用了不存在的卡牌 %s" % [deck_id, card_id])

	var skip := JsonConfig.get_dict(decks, "skip_option")
	if skip.is_empty():
		warnings.append("没有 skip_option，「跳过」将不可用")
	else:
		if not JsonConfig.get_bool(skip, "enabled", false):
			warnings.append("skip_option.enabled=false，跳过入口会被隐藏")
		for raw_type in skip.get("unlocked_towers", []):
			if not tower_ids.has(String(raw_type)):
				errors.append("skip_option 解锁了不存在的塔型 %s" % String(raw_type))


static func _check_enemies(enemies: Dictionary, economy: Dictionary, errors: Array[String], warnings: Array[String]) -> void:
	if enemies.is_empty():
		errors.append("enemies.json 读不到或不是合法 JSON")
		return
	var reward_cfg := JsonConfig.get_dict(economy, "kill_reward")
	var mode := String(reward_cfg.get("mode", "auto"))
	if not ["auto", "table", "auto_with_override"].has(mode):
		errors.append("kill_reward.mode 只能是 auto / table / auto_with_override，当前 %s" % mode)
	if JsonConfig.get_float(reward_cfg, "base_reward", 0.0) <= 0.0:
		errors.append("kill_reward.base_reward 必须为正")
	if JsonConfig.get_float(reward_cfg, "reference_hp", 0.0) <= 0.0:
		errors.append("kill_reward.reference_hp 必须为正")
	if JsonConfig.get_float(reward_cfg, "reference_speed", 0.0) <= 0.0:
		errors.append("kill_reward.reference_speed 必须为正")
	if int(reward_cfg.get("round_to", 0)) < 1:
		errors.append("kill_reward.round_to 必须 ≥ 1")
	if int(reward_cfg.get("min_reward", 0)) >= int(reward_cfg.get("max_reward", 0)):
		errors.append("kill_reward.min_reward 必须小于 max_reward")

	var list := JsonConfig.get_array(enemies, "enemies")
	var ids: Array[String] = []
	for entry in list:
		if typeof(entry) == TYPE_DICTIONARY:
			ids.append(String(entry.get("id", "")))
	var has_boss := ids.has("Boss")
	# 2026-12-06 主策划新增星际忍者；仅扩展目录校验，不改变奖励公式。
	var ordinary_count := 4 if ids.has("N") else 3
	if list.size() != ordinary_count + (1 if has_boss else 0):
		warnings.append("enemies 数量与 A/B/C/N + 可选 Boss 目录不符")
	var seen: Array[String] = []
	var rewards: Dictionary = {}
	for entry in list:
		if typeof(entry) != TYPE_DICTIONARY:
			errors.append("enemies 里有非对象项")
			continue
		var enemy: Dictionary = entry
		var enemy_id := String(enemy.get("id", ""))
		if enemy_id.is_empty():
			errors.append("enemies 里有一项没有 id")
			continue
		if seen.has(enemy_id):
			errors.append("敌人 id 重复：%s" % enemy_id)
		seen.append(enemy_id)
		if not ["A", "B", "C", "N", "Boss"].has(enemy_id):
			warnings.append("未知敌人类型 %s（支持 A/B/C/N + Boss）" % enemy_id)
		if float(enemy.get("hp", 0.0)) <= 0.0:
			errors.append("敌人 %s 的 hp 必须为正" % enemy_id)

		var declared := int(enemy.get("reward_fee", 0))
		if mode == "table" and declared <= 0:
			errors.append("table 模式下敌人 %s 的 reward_fee 必须为正" % enemy_id)
		if mode == "auto" and declared > 0:
			warnings.append("auto 模式会忽略敌人 %s 手填的 reward_fee=%d；要覆盖请把 mode 改成 auto_with_override" % [enemy_id, declared])
		var reward := KillReward.resolve(enemy, reward_cfg)
		rewards[enemy_id] = reward
		if enemy_id != "Boss" and (reward < 20 or reward > 120):
			warnings.append("敌人 %s 按公式算出击杀奖励 %d，超出经验区间 [20,120]，确认系数" % [enemy_id, reward])

	if rewards.size() >= 2:
		var values := rewards.values()
		var same := true
		for value in values:
			if int(value) != int(values[0]):
				same = false
				break
		if same:
			warnings.append("所有敌人的击杀奖励算出来相同；若口径是「按强度定价」，确认血量/加成是否漏改")

static func _check_waves(warnings: Array[String]) -> void:
	# 按 economy.stations 的关数逐关检查；当前 3 关，Boss 关（第 4 关）数据到了
	# 再把 stations 加一条，这里会自动开始校验第 4 份索引。
	var economy := JsonConfig.load_dict(ECONOMY_PATH)
	var station_count := JsonConfig.get_array(economy, "stations").size()
	if station_count <= 0:
		station_count = 3
	for i in station_count:
		var index_path := _wave_index_path(i)
		if not FileAccess.file_exists(index_path):
			warnings.append("%s 不存在，第 %d 关的波次显示会缺数据" % [index_path, i + 1])
			continue
		var index := JsonConfig.load_dict(index_path)
		if index.is_empty():
			warnings.append("%s 读不到，第 %d 关的波次显示会缺数据" % [index_path, i + 1])
			continue
		var files := JsonConfig.get_array(index, "waves")
		var total := JsonConfig.get_int(index, "total_waves", 0)
		if total > 0 and total != files.size():
			warnings.append("%s 的 total_waves=%d 与 files=%d 不一致" % [index_path, total, files.size()])
		for raw_name in files:
			var path := "res://data/waves/" + String(raw_name)
			if not FileAccess.file_exists(path):
				warnings.append("波次文件缺失：%s（检查 P1 three_level_wave_contract 是否已同步）" % path)


## 第 i 关（0 起）的波次索引。L4 已砍，第 4 关是 L5 Boss。
static func _wave_index_path(station_index: int) -> String:
	match station_index:
		0:
			return "res://data/waves/index.json"
		1:
			return "res://data/waves/index_level2.json"
		2:
			return "res://data/waves/index_level3.json"
		3:
			return "res://data/waves/index_level4.json"
	return "res://data/waves/index.json"

static func _tower_ids(towers: Dictionary) -> Array[String]:
	var ids: Array[String] = []
	for entry in JsonConfig.get_array(towers, "towers"):
		if typeof(entry) == TYPE_DICTIONARY:
			ids.append(String(entry.get("id", "")))
	return ids










