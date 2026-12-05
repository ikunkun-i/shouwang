class_name EnemyData
extends Resource
@export_enum("A", "B", "C", "N") var kind: String = "A"
@export var display_name := ""
@export var attack: float = 0.0
@export var max_health: float = 0.0
@export var attack_interval: float = 1.0
@export var attack_radius: float = 30.0
@export var speed: float = 30.0
# 正式普通敌人没有护甲；仅保留P1旧接口测试字段，默认始终为0。
@export var armor: float = 0.0
@export var invisible: bool = false
@export var ignores_blocking: bool = false

static func make(type: String) -> EnemyData:
	var row := BattleCatalog.find_entry("res://data/enemies/enemies.json", "enemies", type)
	if row.is_empty():
		return null
	var data := EnemyData.new()
	data.kind = type
	data.display_name = String(row.get("name",type))
	data.attack = float(row.attack)
	data.max_health = float(row.hp)
	data.attack_interval = float(row.attack_interval)
	data.attack_radius = float(row.attack_radius) * BattleTrack.CELL
	data.speed = float(row.move_speed) * BattleTrack.CELL
	data.invisible = not bool(row.can_be_targeted)
	data.ignores_blocking = not bool(row.can_be_blocked)
	return data
