extends "res://scripts/track.gd"
## I-1-1 白模格网化：旗帜在右，三个菱形基地在左。
## 保留中央宽通道、上下两排塔位、右侧折入通道的入口。
## 手绘未标坐标，以30单位规范化；三条路径在中央通道分道前进。
func _ready() -> void:
	routes = [
		PackedVector2Array([Vector2(450,-90), Vector2(390,-90), Vector2(390,-30), Vector2(30,-30), Vector2(30,-90), Vector2(0,-90)]),
		PackedVector2Array([Vector2(510,0), Vector2(0,0)]),
		PackedVector2Array([Vector2(450,90), Vector2(390,90), Vector2(390,30), Vector2(30,30), Vector2(30,90), Vector2(0,90)])
	]
	for x in range(2, 13):
		for y in [-90.0, -60.0, 60.0, 90.0]:
			slots.append(Vector2(x * CELL, y))
	for x in [-90.0, -60.0]:
		for y in [-30.0, 0.0, 30.0]:
			slots.append(Vector2(x,y))
	# 两处入口卡口是测试预放阻挡塔的位置，单独标在折线处。
	slots.append(Vector2(390,-60))
	slots.append(Vector2(390,60))
	for index in range(slots.size()):
		var marker := Marker2D.new()
		marker.name = "塔位%d" % (index + 1)
		marker.position = slots[index]
		add_child(marker)
	queue_redraw()

func fixture_specs() -> Array[Dictionary]:
	return [
		{"kind":"A", "point":Vector2(120,-90)},
		{"kind":"A", "point":Vector2(180,-90)},
		{"kind":"C", "point":Vector2(360,-90)},
		{"kind":"B", "point":Vector2(390,-60)},
		{"kind":"A", "point":Vector2(-90,0)},
		{"kind":"A", "point":Vector2(-60,0)},
		{"kind":"A", "point":Vector2(120,90)},
		{"kind":"A", "point":Vector2(180,90)},
		{"kind":"C", "point":Vector2(360,90)},
		{"kind":"B", "point":Vector2(390,60)}
	]
