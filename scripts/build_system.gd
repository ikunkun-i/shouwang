class_name BuildSystem
extends Node
var track: BattleTrack
var tower_parent: Node2D
var enemy_source: Callable
var events: CombatEvents
var towers: Array[BattleTower] = []
var serial := 0
# 这是 P1 的依赖注入槽，不声称是 P2 现有接口名。P2 适配器提供 Callable。
# debit 接收 TowerData，原子完成授权/扣费并返回 bool；refund 接收塔并返回 bool。
var debit: Callable
var refund: Callable

func live_towers() -> Array[BattleTower]:
	return towers.filter(func(tower: BattleTower) -> bool: return is_instance_valid(tower) and not tower.dead)

func validate(point: Vector2, stats: TowerData) -> int:
	if stats == null or not stats.kind in ["A", "B", "C"]:
		return -1
	var slot := track.nearest_slot(point)
	if not track.is_available(slot):
		return -1
	if track.choose_facing(track.slots[slot]) == Vector2.ZERO:
		return -1
	return slot

func try_build(point: Vector2, stats: TowerData) -> BattleTower:
	var slot := validate(point, stats)
	if slot < 0 or not debit.is_valid():
		return null
	# 扣费必须在位置、占用、朝向都验证通过后；缺少 P2 依赖直接拒绝。
	# 回调须同步且不重入本方法；P1 从不计算或保存费用余额。
	if not bool(debit.call(stats)):
		return null
	var tower := create_tower(slot, stats)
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
	var slot := validate(point, stats)
	return null if slot < 0 else create_tower(slot, stats)

func create_tower(slot: int, stats: TowerData) -> BattleTower:
	var tower := preload("res://scenes/battle/tower/tower.tscn").instantiate() as BattleTower
	serial += 1
	tower.name = "塔%d" % serial
	tower.slot_id = slot
	tower.position = track.slots[slot]
	tower.configure(stats, track.choose_facing(tower.position))
	tower.enemy_source = enemy_source
	tower.on_destroyed = remove_tower
	track.reserve(slot, tower)
	towers.append(tower)
	tower_parent.add_child(tower)
	return tower

func remove_tower(tower: BattleTower) -> void:
	track.release(tower.slot_id, tower)
	towers.erase(tower)
