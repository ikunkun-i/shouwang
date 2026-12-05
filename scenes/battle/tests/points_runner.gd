extends "res://scenes/battle/tests/local_runner.gd"
## 点数验收入口，与原白模区分；不挂 P2 结算，不自行产生费用或代币。
func _ready() -> void:
	var points := LevelContent.configured_base_points()
	assert(points > 0, "P2 的 base_points_per_base 配置缺失")
	for id in range(1, 4):
		($Battlefield.get_node("基地%d" % id) as BattleBase).configure_points(points)
	super._ready()
