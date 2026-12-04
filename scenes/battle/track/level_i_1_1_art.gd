extends "res://scenes/battle/track/level_i_1_1.gd"
## 只替换第一关的绘制；路径、塔位、择向、占用与容差全部继承白模。
const PLATFORM := preload("res://scenes/battle/track/art/build_platform.png")

const ROAD := preload("res://scenes/battle/track/art/service_road.png")

func _draw() -> void:
	# 道路按真实路径中心铺设，宽度仍为一格；三条中部航路相邻形成宽通道。
	for route in all_route_points():
		draw_polyline(route, Color("32383c"), CELL+5, true)
	# 贴图 UV 取世界坐标，同一路面跨格连续，纹理不会在路口重复叠加变暗。
	var road_cells: Dictionary = {}
	for route in all_route_points():
		for i in range(1,route.size()):
			var direction := (route[i]-route[i-1]).normalized()
			var length := route[i-1].distance_to(route[i])
			for distance in range(0,int(length)+1,30):
				road_cells[route[i-1]+direction*distance] = true
	for center: Vector2 in road_cells:
		var corners := PackedVector2Array([center+Vector2(-15,-15),center+Vector2(15,-15),center+Vector2(15,15),center+Vector2(-15,15)])
		var uv := PackedVector2Array()
		for corner in corners: uv.append((corner+Vector2(120,180))/180.0)
		draw_polygon(corners,PackedColorArray([Color(1.12,1.12,1.12)]),uv,ROAD)
	# 只排序绘制副本，不能重排 slots，否则会改变塔位标识与经济绑定。
	var ordered := slots.duplicate()
	ordered.sort_custom(func(a: Vector2,b: Vector2) -> bool: return a.y<b.y)
	for point in ordered:
		draw_rect(Rect2(point+Vector2(-16,13),Vector2(33,7)),Color(0,0,0,0.28))
		# 顶面中心对齐逻辑塔位，前侧墙只延伸到下方，绝不平移塔或点击判定。
		draw_texture_rect(PLATFORM,Rect2(point+Vector2(-16,-17),Vector2(32,38)),false)
	# 三处入侵信标是地图装饰，入口坐标不变。
	for route in routes:
		var point := route[0]
		draw_circle(point,12,Color(0.8,0.4,0.15,0.12))
		draw_arc(point,11,-PI*0.7,PI*0.7,20,Color("d5a26b"),1,true)
		for side in [-1,1]:
			var foot := point+Vector2(0,side*18)
			draw_rect(Rect2(foot-Vector2(2,7),Vector2(4,14)),Color("272e34"))
			draw_line(foot+Vector2(0,-6),foot+Vector2(0,-2),Color("edb67c"),2,true)
