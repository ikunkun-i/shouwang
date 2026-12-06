class_name TowerData
extends Resource
## P1维护战斗面板；仅造价读取P2，强化倍率由Shop提供。
@export_enum("A", "B", "C", "D") var kind: String = "A"
@export var attack: float = 0.0
@export var max_health: float = 0.0
@export var attack_interval: float = 1.0
@export var cost: int = 0
@export var special_damage: float = 0.0
@export var ray_width: float = 30.0
@export var box_size: Vector2 = Vector2(90.0, 90.0)

const NAMES := {"A":"战塔", "B":"盾塔", "C":"力场高塔", "D":"粉碎沟壕"}
# 保持ABC既有基线；D近身群伤150/1.5秒，血量为盾塔一半。
const COMBAT := {
	"A": [100.0,1000.0,1.0,0.0,0.0],
	"B": [0.0,5000.0,10.0,0.0,0.0],
	"C": [1.0,1250.0,3.0,350.0,0.0],
	"D": [150.0,2500.0,1.5,0.0,0.0],
}
@export var armor: float = 0.0

static func make(type: String) -> TowerData:
	if not COMBAT.has(type): return null
	var data := TowerData.new()
	data.kind = type
	var stats: Array = COMBAT[type]
	data.attack = stats[0]
	data.max_health = stats[1]
	data.attack_interval = stats[2]
	data.special_damage = stats[3]
	data.armor = stats[4]
	# D尚未有P2定价时不伪造免费购买；经济适配器仍拒绝未知塔型。
	var document: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/towers/towers.json"))
	if document is Dictionary:
		for row in document.get("towers", []):
			if row.get("id", "") == type: data.cost = int(row.get("cost",0))
	return data
