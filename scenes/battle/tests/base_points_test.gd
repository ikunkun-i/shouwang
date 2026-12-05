extends SceneTree
var failures := 0
func _initialize() -> void:
	call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
func run() -> void:
	var director := WaveDirector.new()
	director.events = CombatEvents.new()
	root.add_child(director)
	for i in range(3):
		var base := BattleBase.new()
		base.name = "基地%d" % (i + 1)
		base.configure_points(LevelContent.configured_base_points())
		base.events = director.events
		base.on_lost = director.base_destroyed
		root.add_child(base)
		director.bases.append(base)
	for i in range(3):
		var base := director.bases[i]
		for hit in range(3):
			base.receive_leak()
			check(base.health == 2 - hit, "每次漏怪只扣一点")
			check(director.finished == (i == 2 and hit == 2), "仅最后一个基地归零才结束")
		base.receive_leak()
	var bridge: RefCounted = load("res://scripts/economy/combat_facts_bridge.gd").new()
	var losses := 0
	var endings := 0
	for entry in director.events.history:
		if entry.event == &"base_lost":
			losses += 1
			check(bridge._digits_to_int(entry.facts.base_id) in [1, 2, 3], "P2 桥能识别基地编号，不能把 StringName 转成 0")
		if entry.event == &"station_failed": endings += 1
	check(losses == 9 and endings == 1, "九次有效漏怪与一次失败，不重复扣点")
	for base in director.bases: base.queue_free()
	director.queue_free()
	await process_frame
	print("BASE_POINTS failures=%d" % failures)
	quit(0 if failures == 0 else 1)
