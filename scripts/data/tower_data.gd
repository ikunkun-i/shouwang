class_name TowerData
extends Resource
## 三类塔只读P2的data/towers/towers.json；费用只交给P2结算。
@export_enum("A", "B", "C") var kind: String = "A"
@export var attack: float = 0.0
@export var max_health: float = 0.0
@export var attack_interval: float = 1.0
@export var cost: int = 0
@export var special_damage: float = 0.0
@export var ray_width: float = 30.0
@export var box_size: Vector2 = Vector2(90.0, 90.0)

static func make(type: String) -> TowerData:
	var row := BattleCatalog.find_entry("res://data/towers/towers.json", "towers", type)
	if row.is_empty():
		return null
	var data := TowerData.new()
	data.kind = type
	data.attack = float(row.attack)
	data.max_health = float(row.hp)
	data.attack_interval = float(row.attack_interval)
	data.cost = int(row.cost)
	var range_config: Dictionary = row.get("range", {})
	data.ray_width = float(range_config.get("ray_width", 1)) * BattleTrack.CELL
	data.box_size = Vector2(float(range_config.get("box_width", 1)), float(range_config.get("box_height", 1))) * BattleTrack.CELL
	var special: Variant = row.get("special")
	if special is Dictionary:
		data.special_damage = float(special.get("damage", 0.0))
	return data
