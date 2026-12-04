class_name BattleBase
extends Node2D
## 测试配置；不读取或写入 GameState.base_points。
@export var max_health: int = 100
@export var leak_damage: int = 25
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
	if health == 0:
		if events != null:
			events.publish(&"base_lost", {"base_id": name})
		if on_lost.is_valid():
			on_lost.call(self)

func _draw() -> void:
	var shade := Color("d9e0e4") if health > 0 else Color("4a4a4a")
	draw_rect(Rect2(-32, -32, 64, 64), Color("1b2229"))
	draw_rect(Rect2(-32, -32, 64, 64), shade, false, 1.5)
	draw_polyline(PackedVector2Array([Vector2(0,-18), Vector2(18,0), Vector2(0,18), Vector2(-18,0), Vector2(0,-18)]), shade, 2.0)
	draw_rect(Rect2(-27, 25, 54 * float(health) / max_health, 3), shade)
