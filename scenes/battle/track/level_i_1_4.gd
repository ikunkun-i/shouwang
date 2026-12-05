extends "res://scripts/track.gd"
## 照片规范化为30单位格网：右侧旗帜出怪，逆时针绕下沿，再蛇形到左上唯一基地。
## 不存在暗道。照片点阵转为候选塔位，仍通过公共择向/占用规则校验。
func _ready() -> void:
	grid_bounds = Rect2(-30,-30,840,510)
	routes = [PackedVector2Array([
		Vector2(780,210),Vector2(690,210),Vector2(690,30),Vector2(480,30),
		Vector2(480,90),Vector2(570,90),Vector2(570,210),Vector2(600,210),
		Vector2(600,330),Vector2(570,330),Vector2(570,360),Vector2(540,360),
		Vector2(540,420),Vector2(330,420),Vector2(330,390),Vector2(240,390),
		Vector2(240,420),Vector2(0,420),Vector2(0,270),Vector2(150,270),
		Vector2(150,180),Vector2(240,180),Vector2(240,300),Vector2(330,300),
		Vector2(330,210),Vector2(390,210),Vector2(390,270),Vector2(480,270),
		Vector2(480,120),Vector2(60,120)])]
	var road := road_cells()
	for cell in road:
		for side in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
			var point: Vector2 = cell+side*CELL
			if not road.has(point) and point.distance_to(Vector2(60,120))>60 and grid_bounds.has_point(point) and not slots.has(point):
				slots.append(point)
	# 沿路凹角点阵；屏蔽不符合锁定择向口径的候选，避免显示无法建造的塔位。
	slots = slots.filter(func(p: Vector2) -> bool: return choose_facing(p)!=Vector2.ZERO)
	for spec in fixture_specs():
		if not slots.has(spec.point): slots.append(spec.point)
	for i in range(slots.size()):
		var marker := Marker2D.new()
		marker.name = "塔位%d" % (i+1)
		marker.position = slots[i]
		add_child(marker)
	queue_redraw()

func road_cells() -> Array[Vector2]:
	var result: Array[Vector2] = []
	for route in routes:
		for i in range(1,route.size()):
			var direction := (route[i]-route[i-1]).normalized()
			for step in range(int(route[i].distance_to(route[i-1])/CELL)+1):
				var point := route[i-1]+direction*step*CELL
				if not result.has(point): result.append(point)
	return result

func fixture_specs() -> Array[Dictionary]:
	# 独立测试预放，非购买。所有预放塔仍走同一空间合法性检查。
	return [{"kind":"A","point":Vector2(630,30)}, {"kind":"A","point":Vector2(690,120)},
		{"kind":"C","point":Vector2(570,180)}, {"kind":"A","point":Vector2(600,300)},
		{"kind":"C","point":Vector2(540,390)}, {"kind":"A","point":Vector2(450,420)},
		{"kind":"A","point":Vector2(90,420)}, {"kind":"C","point":Vector2(0,330)},
		{"kind":"A","point":Vector2(150,240)}, {"kind":"C","point":Vector2(240,240)},
		{"kind":"A","point":Vector2(330,270)}, {"kind":"C","point":Vector2(480,210)},
		{"kind":"A","point":Vector2(360,120)}, {"kind":"A","point":Vector2(180,120)}]
