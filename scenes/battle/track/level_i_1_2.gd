extends "res://scripts/track.gd"
## I-1-2：两处下方旗帜、上方左右基地、中央基地、外圈与中央纵路。
## 已确认：中央基地上下都可进入。三个目标航路，中央航路保留四个入口分支。
func _ready() -> void:
	grid_bounds = Rect2(-60, -240, 480, 420)
	routes = [
		PackedVector2Array([Vector2(0,150), Vector2(0,-180)]),
		PackedVector2Array([Vector2(360,150), Vector2(360,-180)]),
		PackedVector2Array([Vector2(0,150), Vector2(180,150), Vector2(180,30)])]
	route_variants = {2: {
		&"lower_right": PackedVector2Array([Vector2(360,150),Vector2(180,150),Vector2(180,30)]),
		&"upper_left": PackedVector2Array([Vector2(0,150),Vector2(0,-150),Vector2(180,-150),Vector2(180,30)]),
		&"upper_right": PackedVector2Array([Vector2(360,150),Vector2(360,-150),Vector2(180,-150),Vector2(180,30)])}}
	# 以下点阵保留草图的顶部带、内侧两排、中央侧边和外侧零散塔位。
	for x in range(60,301,30):
		slots.append(Vector2(x,-210))
	for x in [30,60,90,120,150,210,240,270,300,330]:
		for y in [-120,-90]:
			slots.append(Vector2(x,y))
	for x in [30,60,90,120,240,270,300,330]:
		for y in [90,120]:
			slots.append(Vector2(x,y))
	for x in [120,240]:
		for y in [0,30,60]:
			slots.append(Vector2(x,y))
	for x in [-30,390]:
		for y in [-120,0,30,60]:
			slots.append(Vector2(x,y))
	slots.append_array([Vector2(60,0),Vector2(300,0)])
	# 白模验收额外预放路面单位，验证两侧与中央上下的阻挡/伤害。
	# 这是测试部署，不是正式建造表或经济接口，README中单独说明。
	for spec in fixture_specs():
		if not slots.has(spec.point):
			slots.append(spec.point)
	for index in range(slots.size()):
		var marker := Marker2D.new()
		marker.name = "塔位%d" % (index+1)
		marker.position = slots[index]
		add_child(marker)
	queue_redraw()

func fixture_specs() -> Array[Dictionary]:
	return [
		{"kind":"A","point":Vector2(0,-120)},
		{"kind":"A","point":Vector2(0,-90)},
		{"kind":"B","point":Vector2(0,0)},
		{"kind":"C","point":Vector2(0,60)},
		{"kind":"A","point":Vector2(360,-120)},
		{"kind":"A","point":Vector2(360,-90)},
		{"kind":"B","point":Vector2(360,0)},
		{"kind":"C","point":Vector2(360,60)},
		{"kind":"A","point":Vector2(180,-90)},
		{"kind":"C","point":Vector2(180,-30)},
		{"kind":"C","point":Vector2(180,90)},
		{"kind":"B","point":Vector2(180,120)}]
