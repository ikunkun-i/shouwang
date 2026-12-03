extends Resource
## P1 本地判定结果；使用 Resource 自带 changed，不新增冻结总线信号。
## P3 可订阅 changed 后按 reason 在 point 显示红色反馈；正式接线待团队确认。
var point := Vector2.ZERO
var slot_id := -1
var reason: StringName = &""

func report(at: Vector2, slot: int, why: StringName) -> void:
	point = at
	slot_id = slot
	reason = why
	emit_changed()
