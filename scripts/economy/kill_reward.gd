extends RefCounted
## 击杀奖励的「按强度自动计算」（P2）。
##
## 2026-12-03 主策划口径：击杀费用按敌人强度定，不写死。
## 强度不直接拍一个数字，而是从 data/enemies 的面板推：
##   reward = round(基准 × (血量/参考血量)^血量权重 × 威胁系数 × (速度/参考速度)^速度权重)
## 威胁系数由敌人的特殊能力叠加：不可索敌（隐身）、远程（攻击半径 > 1 格）、不可阻挡。
##
## 全部系数在 data/economy.json 的 kill_reward 里，改数值不用改代码。
## 三种模式：
##   auto                —— 一律按公式算，reward_fee 只作展示/对照
##   table               —— 一律用 data/enemies 里手填的 reward_fee
##   auto_with_override  —— reward_fee > 0 时用手填值，否则按公式
##
## 稳定性：结果取整到 round_to 的倍数并夹在 [min_reward, max_reward]，
## 保证调敌人血量时费用不会突然暴涨或归零。

const FALLBACK_CONFIG := {
	"mode": "auto",
	"base_reward": 50.0,
	"reference_hp": 700.0,
	"reference_speed": 1.0,
	"hp_weight": 1.0,
	"speed_weight": 0.0,
	"threat_bonus": {"stealth": 0.3, "ranged": 0.2, "unblockable": 0.1},
	"max_threat": 1.5,
	"round_to": 5,
	"min_reward": 20,
	"max_reward": 200,
	"overrides": {},
}


## 按公式算一只敌人的击杀奖励。enemy 是 data/enemies 里的一条配置。
static func compute(enemy: Dictionary, config: Dictionary) -> int:
	var cfg := _merged(config)
	var hp := maxf(float(enemy.get("hp", 0.0)), 0.0)
	var ref_hp := maxf(float(cfg["reference_hp"]), 1.0)
	var hp_weight := maxf(float(cfg["hp_weight"]), 0.0)

	var speed := maxf(float(enemy.get("move_speed", 1.0)), 0.0)
	var ref_speed := maxf(float(cfg["reference_speed"]), 0.001)
	var speed_weight := maxf(float(cfg["speed_weight"]), 0.0)

	var threat := 1.0
	var bonuses: Dictionary = cfg["threat_bonus"]
	if not bool(enemy.get("can_be_targeted", true)):
		threat += float(bonuses.get("stealth", 0.0))
	if float(enemy.get("attack_radius", 1)) > 1.0:
		threat += float(bonuses.get("ranged", 0.0))
	# 隐身敌人本来就不能被阻挡，不再重复加「不可阻挡」，避免同一特性算两次。
	if not bool(enemy.get("can_be_blocked", true)) and bool(enemy.get("can_be_targeted", true)):
		threat += float(bonuses.get("unblockable", 0.0))
	threat = minf(threat, maxf(float(cfg["max_threat"]), 1.0))

	var raw := float(cfg["base_reward"]) * pow(hp / ref_hp, hp_weight) * threat * pow(speed / ref_speed, speed_weight)
	var step := maxi(int(cfg["round_to"]), 1)
	var rounded := JsonConfig.round_half_up(raw / float(step)) * step
	return clampi(rounded, int(cfg["min_reward"]), int(cfg["max_reward"]))


## 按模式取一只敌人的实际奖励：手填优先、显式 override 优先，否则按公式。
static func resolve(enemy: Dictionary, config: Dictionary) -> int:
	var cfg := _merged(config)
	var overrides: Dictionary = cfg["overrides"]
	var enemy_id := String(enemy.get("id", ""))
	if overrides.has(enemy_id):
		return int(overrides[enemy_id])
	var mode := String(cfg["mode"])
	var declared := int(enemy.get("reward_fee", 0))
	if mode == "table":
		return declared if declared > 0 else compute(enemy, config)
	if mode == "auto_with_override" and declared > 0:
		return declared
	return compute(enemy, config)


## 把配置和默认值合并，缺字段不会崩。
static func _merged(config: Dictionary) -> Dictionary:
	var cfg := FALLBACK_CONFIG.duplicate(true)
	for key in config.keys():
		if key == "threat_bonus" and typeof(config[key]) == TYPE_DICTIONARY:
			var bonuses: Dictionary = cfg["threat_bonus"]
			for bonus_key in config[key].keys():
				bonuses[bonus_key] = config[key][bonus_key]
			cfg["threat_bonus"] = bonuses
		else:
			cfg[key] = config[key]
	return cfg

