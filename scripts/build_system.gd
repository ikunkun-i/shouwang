class_name BuildSystem
extends Node
var track: BattleTrack
var tower_parent: Node2D
var enemy_source: Callable
var events: CombatEvents
var towers: Array[BattleTower] = []
var serial := 0
var placement_result = preload("res://scripts/data/placement_result.gd").new()
var _building := false
# 这是 P1 的依赖注入槽，不声称是 P2 现有接口名。P2 适配器提供 Callable。
# debit 接收 TowerData，原子完成授权/扣费并返回 bool；refund 接收塔并返回 bool。
var debit: Callable
var refund: Callable

func live_towers() -> Array[BattleTower]:
	return towers.filter(func(tower: BattleTower) -> bool: return is_instance_valid(tower) and not tower.dead)

func placement_reason(point: Vector2, stats: TowerData) -> StringName:
	if track == null or stats == null or not stats.kind in ["A", "B", "C", "D"]:
		return &"invalid_kind"
	if stats.kind in ["B", "D"]:
		if track.ensure_trench_slot(point) < 0: return &"road_required"
	var slot := track.nearest_slot(point)
	if slot < 0:
		return &"outside_slot"
	if not track.is_available(slot):
		return &"occupied"
	var center := track.slots[slot]
	# All road cells, including pre-authored slots, are reserved for B/D.
	if stats.kind in ["A", "C"] and track.on_road(center,BattleTrack.CELL-0.001): return &"road_forbidden"
	if stats.kind in ["B", "D"]:
		if not track.on_road(center): return &"road_required"
		if enemy_source.is_valid():
			for enemy: BattleEnemy in enemy_source.call():
				if is_instance_valid(enemy) and not enemy.dead:
					var distance := (enemy.position-center).abs()
					if distance.x<27.5 and distance.y<27.5: return &"enemy_occupied"
	# 即使两个不同塔位标识相邻，也不能让整格占地面积重叠。
	for tower in live_towers():
		var offset := (tower.position - center).abs()
		if offset.x < BattleTrack.CELL - 0.001 and offset.y < BattleTrack.CELL - 0.001:
			return &"overlap"
	for blocked in track.blocked_cells:
		var offset := (blocked - center).abs()
		if offset.x < BattleTrack.CELL - 0.001 and offset.y < BattleTrack.CELL - 0.001:
			return &"blocked"
	if stats.kind == "A" and track.choose_facing(center) == Vector2.ZERO and not track.expanded_cells.has(center):
		return &"no_facing"
	return &""

func validate(point: Vector2, stats: TowerData) -> int:
	return track.nearest_slot(point) if placement_reason(point, stats) == &"" else -1

func try_build(point: Vector2, stats: TowerData, card_id: StringName = &"") -> BattleTower:
	if _building:
		return null
	var reason := placement_reason(point, stats)
	var slot := validate(point, stats)
	if reason != &"" or not debit.is_valid():
		placement_result.report(point, slot, reason if reason != &"" else &"economy_unavailable")
		return null
	# 所有空间判定通过才请求 P2 扣费；锁住同步回调，防止费用信号重入重复建塔。
	_building = true
	var paid := false
	if card_id != &"":
		var adapter := debit.get_object()
		if is_instance_valid(adapter) and adapter.has_method("debit_with_card"):
			paid = bool(adapter.call("debit_with_card",card_id,stats,slot))
	else:
		paid = bool(debit.call(stats))
	if not paid:
		_building = false
		placement_result.report(point, slot, &"payment_rejected")
		return null
	var tower := create_tower(slot, stats)
	_building = false
	placement_result.report(point, slot, &"")
	if events != null:
		events.publish(&"tower_built", {"tower_id": tower.name, "slot_id": slot, "kind": stats.kind})
	return tower

func try_sell(tower: BattleTower) -> bool:
	if not is_instance_valid(tower) or tower.dead or not towers.has(tower) or not refund.is_valid():
		return false
	# 退款比例完全由 P2 决定；成功退款后才释放塔位并发布事实。
	if not bool(refund.call(tower)):
		return false
	tower.dead = true
	remove_tower(tower)
	if events != null:
		events.publish(&"tower_sold", {"tower_id": tower.name, "slot_id": tower.slot_id})
	tower.queue_free()
	return true

func place_fixture(point: Vector2, stats: TowerData) -> BattleTower:
	# 仅独立测试预放单位，既不是购买，也不发 tower_built 避免误触发经济。
	var reason := placement_reason(point, stats)
	var slot := validate(point, stats)
	if reason != &"":
		placement_result.report(point, slot, reason)
		return null
	var tower := create_tower(slot, stats)
	placement_result.report(point, slot, &"")
	return tower

func create_tower(slot: int, stats: TowerData) -> BattleTower:
	var tower := preload("res://scenes/battle/tower/tower.tscn").instantiate() as BattleTower
	serial += 1
	tower.name = "塔%d" % serial
	tower.slot_id = slot
	tower.position = track.slots[slot]
	var direction := track.choose_facing(tower.position)
	tower.configure(stats, direction if direction != Vector2.ZERO else Vector2.RIGHT)
	tower.enemy_source = enemy_source
	tower.on_destroyed = remove_tower
	track.reserve(slot, tower)
	towers.append(tower)
	tower_parent.add_child(tower)
	return tower

func remove_tower(tower: BattleTower) -> void:
	track.release(tower.slot_id, tower)
	towers.erase(tower)
