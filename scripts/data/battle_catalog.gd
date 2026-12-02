class_name BattleCatalog
extends RefCounted
## 只读P2统一数值表；不写data/，不建立第二套经济配置。
static var cache: Dictionary = {}

static func find_entry(path: String, collection: String, id: String) -> Dictionary:
	if not cache.has(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not parsed is Dictionary:
			push_error("战斗数值表不是合法JSON对象：" + path)
			return {}
		cache[path] = parsed
	for entry: Variant in cache[path].get(collection, []):
		if entry is Dictionary and String(entry.get("id", "")) == id:
			return entry.duplicate(true)
	push_error("战斗数值表缺少 %s：%s" % [id, path])
	return {}
