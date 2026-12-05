class_name BattleBase
extends Node2D
## 测试配置；不读取或写入 GameState.base_points。
@export var max_health: int = 100
@export var leak_damage: int = 25
@export var points_mode := false
var health: int = 100
var events: CombatEvents
var on_lost: Callable

func _ready() -> void:
	health = max_health
	queue_redraw()

func receive_leak() -> void:
	if health <= 0:
		return
	health = maxi(0, health - leak_damage)
	queue_redraw()
	# 点数模式下每次有效漏怪只发布一次，经济扣点仍由 P2 桥处理。
	if points_mode and events != null:
		events.publish(&"base_lost", {"base_id": String(name)})
	if health == 0:
		if not points_mode and events != null:
			events.publish(&"base_lost", {"base_id": String(name)})
		if on_lost.is_valid():
			on_lost.call(self)

## 由装配器显式启用；点数必须来自 P2 配置，不在 P1 另设经济值。
func configure_points(points: int) -> void:
	assert(points > 0, "基地初始点数必须大于零")
	points_mode = true
	max_health = points
	leak_damage = 1
	health = points
	queue_redraw()

## Boss 本体未定稿；提供一次性摧毁事实，不额外发普通漏怪扣点。
func destroy_remaining_points() -> void:
	if not points_mode or health <= 0:
		return
	var remaining := health
	health = 0
	queue_redraw()
	if events != null:
		events.publish(&"base_destroyed", {"base_id": String(name), "points_lost": remaining})
	if on_lost.is_valid():
		on_lost.call(self)

func _draw() -> void:
	var shade := Color("d9e0e4") if health > 0 else Color("4a4a4a")
	draw_rect(Rect2(-32, -32, 64, 64), Color("1b2229"))
	draw_rect(Rect2(-32, -32, 64, 64), shade, false, 1.5)
	draw_polyline(PackedVector2Array([Vector2(0,-18), Vector2(18,0), Vector2(0,18), Vector2(-18,0), Vector2(0,-18)]), shade, 2.0)
	draw_rect(Rect2(-27, 25, 54 * float(health) / max_health, 3), shade)
