class_name BattleTrack
extends Node2D
const CELL := 30.0
const SNAP_TOLERANCE := 12.0
var routes: Array[PackedVector2Array] = []
var slots: Array[Vector2] = []
var trench_cells: Array[Vector2] = []
var expanded_cells: Array[Vector2] = []
var occupied: Dictionary = {}
var blocked_cells: Array[Vector2] = []
# 每个目标航路可有多条入口分支；敌人保存分支名，运行中不改写路径。
var route_variants: Dictionary = {}
@export var grid_bounds := Rect2(-60, -135, 600, 270)

func has_route(route_id: int, variant: StringName = &"") -> bool:
	return route_id >= 0 and route_id < routes.size() and (variant == &"" or route_variants.get(route_id, {}).has(variant))

func route_points(route_id: int, variant: StringName = &"") -> PackedVector2Array:
	if variant == &"":
		return routes[route_id]
	return route_variants[route_id][variant]

func all_route_points() -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = routes.duplicate()
	for variants: Dictionary in route_variants.values():
		for points: PackedVector2Array in variants.values():
			result.append(points)
	return result

func route_length(route_id: int, variant: StringName = &"") -> float:
	var total := 0.0
	var points := route_points(route_id, variant)
	for index in range(1, points.size()):
		total += points[index - 1].distance_to(points[index])
	return total

func sample(route_id: int, progress: float, variant: StringName = &"") -> Vector2:
	var points := route_points(route_id, variant)
	var remaining := maxf(progress, 0.0)
	for index in range(1, points.size()):
		var segment_length := points[index - 1].distance_to(points[index])
		if remaining <= segment_length:
			return points[index - 1].lerp(points[index], remaining / segment_length)
		remaining -= segment_length
	return points[-1]

func direction_at(route_id: int, progress: float, variant: StringName = &"") -> Vector2:
	var points := route_points(route_id, variant)
	var remaining := maxf(progress, 0.0)
	for index in range(1, points.size()):
		var length := points[index - 1].distance_to(points[index])
		if remaining < length - 0.0001:
			return (points[index] - points[index - 1]).normalized()
		remaining -= length
	return (points[-1] - points[-2]).normalized()

func next_corner_progress(route_id: int, progress: float, variant: StringName = &"") -> float:
	var distance := 0.0
	var points := route_points(route_id, variant)
	for index in range(1, points.size()):
		distance += points[index - 1].distance_to(points[index])
		if distance > progress + 0.0001:
			return distance
	return distance

func nearest_slot(point: Vector2) -> int:
	# 容差内选最近中心，避免重叠容差区先匹配到更远的塔位。
	var best := -1
	var distance := SNAP_TOLERANCE + 0.0001
	for index in range(slots.size()):
		var current := point.distance_to(slots[index])
		if current <= SNAP_TOLERANCE and current < distance:
			distance = current
			best = index
	return best

func is_available(slot_id: int) -> bool:
	return slot_id >= 0 and slot_id < slots.size() and not occupied.has(slot_id)

func reserve(slot_id: int, tower: Node2D) -> void:
	occupied[slot_id] = tower
	queue_redraw()

func release(slot_id: int, tower: Node2D) -> void:
	# 防止旧塔延迟销毁时误释放已经被新塔复用的位置。
	if occupied.get(slot_id) == tower:
		occupied.erase(slot_id)
		queue_redraw()

func choose_facing(point: Vector2) -> Vector2:
	var best := Vector2.ZERO
	var best_length := 0.0
	# 同长度暂按右、下、左、上的固定顺序，确保测试可重复。
	for facing in [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]:
		var length := reverse_overlap(point, facing)
		if length > best_length + 0.0001:
			best_length = length
			best = facing
	return best

func reverse_overlap(point: Vector2, facing: Vector2) -> float:
	var best := 0.0
	for route in all_route_points():
		var accumulated := 0.0
		for index in range(1, route.size()):
			var start := route[index - 1]
			var finish := route[index]
			var movement := (finish - start).normalized()
			var side := Vector2(-facing.y, facing.x)
			# 必须是反向来敌，路线中心须落在整格宽射线内。
			if movement.dot(facing) > -0.999 or absf((start - point).dot(side)) > CELL * 0.5 + 0.001:
				accumulated = 0.0
				continue
			var far := maxf((start - point).dot(facing), (finish - point).dot(facing))
			var near := maxf(0.0, minf((start - point).dot(facing), (finish - point).dot(facing)))
			if far <= near:
				accumulated = 0.0
				continue
			accumulated += far - near
			best = maxf(best, accumulated)
	return best

func _draw() -> void:
	# 白模：格子为 30 世界单位；显示放大不改变战斗距离。
	for x in range(int(ceil(grid_bounds.position.x / CELL)), int(floor(grid_bounds.end.x / CELL)) + 1):
		draw_line(Vector2(x * CELL, grid_bounds.position.y), Vector2(x * CELL, grid_bounds.end.y), Color(1,1,1,0.045))
	for y in range(int(ceil(grid_bounds.position.y / CELL)), int(floor(grid_bounds.end.y / CELL)) + 1):
		draw_line(Vector2(grid_bounds.position.x, y * CELL), Vector2(grid_bounds.end.x, y * CELL), Color(1,1,1,0.045))
	var drawn_spawns: Array[Vector2] = []
	for route in all_route_points():
		draw_polyline(route, Color("42484c"), CELL)
		draw_polyline(route, Color("a8afb4"), 1.0)
		for index in range(1, route.size()):
			var middle := (route[index-1] + route[index]) * 0.5
			var direction := (route[index] - route[index-1]).normalized()
			var side := Vector2(-direction.y, direction.x)
			draw_polyline(PackedVector2Array([middle-direction*5+side*4, middle, middle-direction*5-side*4]), Color("d6dadd"), 1.0)
		var spawn := route[0]
		# 多条分支共用同一旗帜，地图仍只显示真实的两个出怪口。
		if not drawn_spawns.has(spawn):
			drawn_spawns.append(spawn)
	# 统一最后画旗帜，避免共用入口的后续道路覆盖旗面。
	for spawn in drawn_spawns:
		draw_line(spawn + Vector2(0,-18), spawn + Vector2(0,18), Color.WHITE, 1.5)
		draw_colored_polygon(PackedVector2Array([spawn+Vector2(0,-18), spawn+Vector2(12,-13), spawn+Vector2(0,-8)]), Color.WHITE)
	for index in range(slots.size()):
		var p := slots[index]
		draw_rect(Rect2(p-Vector2.ONE*14, Vector2.ONE*28), Color(0.7,0.75,0.8,0.1))
		draw_rect(Rect2(p-Vector2.ONE*14, Vector2.ONE*28), Color("6a737a"), false, 0.8)
		if not occupied.has(index):
			draw_circle(p, 1.5, Color("aab2b8"))

# 路面判定共享给沟壕和开辟；禁止装饰塔台侵入通路。
func on_road(point: Vector2, margin: float = 0.01) -> bool:
	for route in all_route_points():
		for i in range(1,route.size()):
			if Geometry2D.get_closest_point_to_segment(point,route[i-1],route[i]).distance_to(point) <= margin:
				return true
	return false

func ensure_trench_slot(point: Vector2) -> int:
	var center := point.snapped(Vector2.ONE*CELL)
	if point.distance_to(center)>SNAP_TOLERANCE or not on_road(center): return -1
	# 出入口必须留空，避免出生重叠和基地重叠。
	for route in all_route_points():
		if center.distance_to(route[0])<CELL or center.distance_to(route[-1])<CELL: return -1
	var index := slots.find(center)
	if index < 0:
		index = slots.size()
		slots.append(center)
		trench_cells.append(center)
	return index
