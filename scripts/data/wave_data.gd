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

## 解析 P2 wave/v1 与 wave/v2。返回错误而非默默把未知路径塞到 route 0；不修改原 JSON。
## 顶层 path_id 是组默认值，spawn 可覆盖 path_id 和 route_variant。
static func parse_document(document: Dictionary, paths: Dictionary, route_track: BattleTrack) -> Dictionary:
	var errors: Array[String] = []
	var wave := WaveData.new()
	var spawns: Variant = document.get("spawns")
	if document.get("_schema", "") not in ["wave/v1", "wave/v2"] or not spawns is Array or spawns.is_empty():
		return {"wave": null, "errors": ["需要 wave/v1 或 wave/v2 和非空 spawns"]}
	var delay: Variant = document.get("delay_after_wave", 4.0)
	if not (delay is int or delay is float) or not is_finite(float(delay)) or float(delay) < 0:
		return {"wave": null, "errors": ["delay_after_wave 必须是非负有限数值"]}
	wave.delay_after_wave = float(delay)
	for raw: Variant in spawns:
		if not raw is Dictionary:
			errors.append("spawn 必须是对象")
			continue
		var path := String(raw.get("path_id", document.get("path_id", "")))
		var variant := StringName(raw.get("route_variant", ""))
		var kind := String(raw.get("enemy_id", ""))
		var count_value: Variant = raw.get("count", 0)
		var interval_value: Variant = raw.get("interval", 0)
		var start_value: Variant = raw.get("start_delay", 0)
		if not (count_value is int or count_value is float) or not (interval_value is int or interval_value is float) or not (start_value is int or start_value is float):
			errors.append("count、interval、start_delay 必须是数值")
			continue
		if not is_finite(float(count_value)) or not is_finite(float(interval_value)) or not is_finite(float(start_value)):
			errors.append("投放参数必须是有限数值")
			continue
		if not paths.has(path) or not route_track.has_route(int(paths.get(path, -1)), variant):
			errors.append("不存在的 path_id / route_variant：%s / %s" % [path, variant])
			continue
		if kind not in ["A", "B", "C", "N"] or float(count_value) != floor(float(count_value)) or int(count_value) <= 0 or float(interval_value) < 0 or float(start_value) < 0:
			errors.append("敌型、数量或投放时间非法")
			continue
		wave.entries.append({"kind": kind, "route": int(paths[path]), "variant": variant,
			"count": int(count_value), "interval": float(interval_value), "start": float(start_value)})
	return {"wave": wave if errors.is_empty() else null, "errors": errors}

## 交付真实波次结构供 P2 对表，保留所有路线分支和时间，不生成经济规划值。
func to_document(level_number: int, number: int) -> Dictionary:
	var spawns: Array[Dictionary] = []
	for entry in entries:
		spawns.append({"enemy_id": entry.kind, "path_id": "path_%d" % (int(entry.route) + 1),
			"route_variant": String(entry.get("variant", "")), "count": int(entry.get("count", 1)),
			"interval": float(entry.get("interval", 2.0)), "start_delay": float(entry.get("start", 0.0))})
	return {"_schema": "wave/v1", "level": level_number, "wave_index": number, "delay_after_wave": delay_after_wave, "spawns": spawns}
