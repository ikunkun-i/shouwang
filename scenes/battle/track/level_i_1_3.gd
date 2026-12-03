extends "res://scripts/track.gd"
## I-1-3 白模：中央三处旗帜出怪，左侧、右上、下方菱形为基地。
## 用户确认没有暗道；所有路径均为连续直角折线，交叉处不瞬移、不换路。
## 手绘没有精确坐标，按30单位格网规范化；每个基地保留两侧进攻分支。
func _ready() -> void:
	grid_bounds = Rect2(-210, -240, 450, 540)
	routes = [
		PackedVector2Array([Vector2(0,0),Vector2(0,-90),Vector2(-30,-90),Vector2(-30,-150),Vector2(-150,-150),Vector2(-150,-30)]),
		PackedVector2Array([Vector2(30,0),Vector2(30,-30),Vector2(0,-30),Vector2(0,-90),Vector2(180,-90),Vector2(180,-180),Vector2(120,-180)]),
		PackedVector2Array([Vector2(30,30),Vector2(30,60),Vector2(-120,60),Vector2(-120,210),Vector2(0,210)])]
	route_variants = {
		0: {&"lower": PackedVector2Array([Vector2(0,0),Vector2(0,60),Vector2(-180,60),Vector2(-180,-30),Vector2(-150,-30)])},
		1: {&"outer": PackedVector2Array([Vector2(30,0),Vector2(180,0),Vector2(180,-180),Vector2(120,-180)])},
		2: {&"right": PackedVector2Array([Vector2(30,30),Vector2(30,60),Vector2(90,60),Vector2(90,240),Vector2(0,240),Vector2(0,210)])}}
	# 点阵对应草图的沿路塔位，基地周围留空；合法朝向仍由通用建造系统判断。
	for x in [-120,-90,-60]:
		slots.append(Vector2(x,-120))
	for point in [Vector2(-120,-90),Vector2(-60,-90),Vector2(-60,-30),Vector2(-30,-30),Vector2(-60,0),Vector2(-30,0),Vector2(-150,0),Vector2(-150,30),Vector2(-120,30),Vector2(-210,30),Vector2(-180,90)]:
		slots.append(point)
	for x in [30,60,90]:
		slots.append(Vector2(x,-60))
	for point in [Vector2(60,-30),Vector2(90,-30),Vector2(150,-120),Vector2(180,-210),Vector2(210,-90),Vector2(210,-60),Vector2(210,0),Vector2(-30,30),Vector2(60,30)]:
		slots.append(point)
	for y in [90,120,150,180]:
		slots.append(Vector2(120,y))
	for y in [90,120,150]:
		slots.append(Vector2(-90,y))
	for x in [0,30,60]:
		slots.append(Vector2(x,90))
	slots.append_array([Vector2(60,180),Vector2(60,210),Vector2(90,270)])
	# 与前两关一致：路面预放塔只用于独立验收，不购买、不触发扣费。
	for spec in fixture_specs():
		if not slots.has(spec.point): slots.append(spec.point)
	for index in range(slots.size()):
		var marker := Marker2D.new()
		marker.name = "塔位%d" % (index+1)
		marker.position = slots[index]
		add_child(marker)
	queue_redraw()

func fixture_specs() -> Array[Dictionary]:
	return [
		{"kind":"A","point":Vector2(-60,-150)},
		{"kind":"A","point":Vector2(-150,-90)},
		{"kind":"C","point":Vector2(-150,-120)},
		{"kind":"B","point":Vector2(-90,-150)},
		{"kind":"A","point":Vector2(-180,0)},
		{"kind":"C","point":Vector2(-180,30)},
		{"kind":"A","point":Vector2(180,-150)},
		{"kind":"A","point":Vector2(180,-120)},
		{"kind":"B","point":Vector2(180,-60)},
		{"kind":"C","point":Vector2(180,-30)},
		{"kind":"A","point":Vector2(120,-90)},
		{"kind":"C","point":Vector2(60,-90)},
		{"kind":"A","point":Vector2(-120,180)},
		{"kind":"A","point":Vector2(-120,150)},
		{"kind":"C","point":Vector2(-120,120)},
		{"kind":"B","point":Vector2(-120,90)},
		{"kind":"A","point":Vector2(90,210)},
		{"kind":"C","point":Vector2(90,150)}]
