class_name WaveData
extends Resource
## 每条投放记录明确指定敌人、航路、数量与间隔，时间相对波次起点。
@export var entries: Array[Dictionary] = []
@export var delay_after_wave: float = 4.0

func schedule() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry in entries:
		for index in range(int(entry.get("count", 1))):
			result.append({"time": float(entry.get("start", 0.0)) + index * float(entry.get("interval", 2.0)),
				"kind": String(entry.get("kind", "A")), "route": int(entry.get("route", 0)), "variant": StringName(entry.get("variant", ""))})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.time < b.time)
	return result
