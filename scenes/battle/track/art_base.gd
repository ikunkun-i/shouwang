extends "res://scripts/base.gd"
## 只覆盖基地外观，生命、漏怪扣点与 base_lost 行为全部继承。
const BUNKER := preload("res://scenes/battle/track/art/evacuation_bunker.png")
func _draw() -> void:
	draw_rect(Rect2(-35,22,72,17),Color(0,0,0,0.3))
	draw_texture_rect(BUNKER,Rect2(-34,-44,68,82),false,Color.WHITE if health>0 else Color(0.35,0.35,0.35))
	draw_rect(Rect2(-22,40,44,2),Color("16242a"))
	draw_rect(Rect2(-22,40,44*float(health)/max_health,2),Color("8ad2e0"))
