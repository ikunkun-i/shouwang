class_name CombatEvents
extends Resource
## 本地诊断事实流，不是 SignalBus，也不声明或猜测冻结信号的参数。
## changed 为 Resource 自带信号；接入全队时由 P2 提供适配回调再转发正式信号。
var history: Array[Dictionary] = []
var forward_fact: Callable

func publish(event_name: StringName, facts: Dictionary = {}) -> void:
	var entry := {"event": event_name, "facts": facts.duplicate()}
	history.append(entry)
	if history.size() > 128:
		history.pop_front()
	emit_changed()
	if forward_fact.is_valid():
		forward_fact.call(event_name, facts)
