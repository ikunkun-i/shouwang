extends Node
## 事件 → 音效接线层。
##
## 为什么单独一层，而不是让各界面自己播：
## 1. Audio（scripts/core/audio.gd）只负责「怎么播」，它不知道游戏里发生了什么；
## 2. 如果每个界面自己播，「击杀音」就会散落在 HUD、塔牌栏、结算面板里各写一遍，
##    改一次音量要改五处。集中在这里一张表，加一个音效 = 加一行。
##
## 音效文件按约定路径自动加载：res://assets/audio/sfx/<键名>.wav（或 .ogg / .mp3）。
## 素材目前一个都还没交，所以缺文件时**不报错、不崩**：启动时汇总警告一次，
## 之后的 play() 静默返回 false。美术把文件按名字放进目录即可发声，不用改代码。
## 这条规则很重要——把「缺素材」变成缺资源时的正常状态，而不是运行期逐条刷红。

const SOUND_DIR := "res://assets/audio/sfx/"
## 同一个键尝试的扩展名顺序。Godot 里 .wav 与 .ogg 都直接 load 成 AudioStream，
## 不需要 .import 之外的额外处理。
const SOUND_EXTS: Array[String] = [".wav", ".ogg", ".mp3"]

## 音效键 → 默认音量（dB）。这张表同时是「有哪些音效」的清单：
## 键在表里、文件不在磁盘上，就是「还没交素材」。
## 击杀与建造音压低一些，短促音效叠在一起会比背景音乐吵得多。
const VOLUME_DB := {
	&"build": -6.0,
	&"sell": -8.0,
	&"kill": -12.0,
	&"denied": -6.0,
	&"wave_start": -5.0,
	&"station_start": -5.0,
	&"victory": -3.0,
	&"defeat": -3.0,
	&"base_lost": -4.0,
	&"purchase": -6.0,
	&"upgrade": -5.0,
	&"card": -7.0,
	&"shop_open": -6.0,
	&"run_start": -4.0,
}

## 同一个键两次发声的最短间隔（秒）。没有这道闸，一波敌人同时死会瞬间占满
## 8 路音效池（Audio.SFX_POOL_SIZE），把别的音效（建造、购买）挤掉。
const DEFAULT_COOLDOWN := 0.035

## 个别键单独放宽。击杀是全场最高频事件，0.035 秒仍然会糊成一片噪声。
const COOLDOWN := {
	&"kill": 0.08,
	&"card": 0.06,
}

## 键 → 已加载的 AudioStream。缺文件的键不在里面。
var _streams: Dictionary = {}
## 已登记的缺文件键名，启动时汇总警告一次。
var _missing: PackedStringArray = []
## 键 → 上次发声的时间戳（毫秒）。用于节流。
var _last_played: Dictionary = {}
## 总开关。设置界面将来接这里；现在没有设置界面，先留着接口。
var _enabled := true


func _ready() -> void:
	# 暂停时也要能出声：暂停菜单里点「继续」该有一下反馈音，
	# 而默认的 PROCESS_MODE_INHERIT 会让本节点随 get_tree().paused 一起停住。
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_streams()
	_connect_signals()
	_warn_missing()


# ---------------------------------------------------------------- 加载与接线


## 按约定路径把 VOLUME_DB 里每个键的音效找出来。
## 找不到的记进 _missing，不在这里逐条报错——启动时统一说一次就够。
func _load_streams() -> void:
	for key in VOLUME_DB.keys():
		var stream := _load_one(key)
		if stream == null:
			_missing.append(String(key))
		else:
			_streams[key] = stream


## 找一个键对应的音效文件。尝试多种扩展名，是因为美术交 .ogg 还是 .wav 说不准，
## 而写死一种会让「文件明明放对了却没声音」变成一场排查。
func _load_one(key: StringName) -> AudioStream:
	for ext in SOUND_EXTS:
		var path := "%s%s%s" % [SOUND_DIR, key, ext]
		if not ResourceLoader.exists(path):
			continue
		var res := load(path)
		if res is AudioStream:
			return res
		# 路径对但类型不对（比如误放了图片），这条要说清楚，否则会当成没文件。
		push_warning("AudioFeedback: %s 存在但不是 AudioStream，已跳过" % path)
	return null


## 信号 → 音效。整张映射就是这一段，改音效只动这里。
##
## 只订「已经发生」的事实（过去式信号）与「操作被拒」两类：
## `xxx_requested` 是 P2 请 P1 去办事，玩家此时还看不到结果，
## 在这儿配音会在结果出来之前就响，等于提前剧透。
func _connect_signals() -> void:
	# 建造 / 拆除
	SignalBus.tower_built.connect(func(_id: int, _type: StringName) -> void:
		play(&"build"))
	SignalBus.tower_sold.connect(func(_id: int, _refund: int) -> void:
		play(&"sell"))
	# 击杀与基地
	SignalBus.enemy_killed.connect(func(_id: int, _reward: int) -> void:
		play(&"kill"))
	SignalBus.base_lost.connect(func(_id: int) -> void:
		play(&"base_lost"))
	# 波次与小关
	SignalBus.wave_started.connect(func(_index: int) -> void:
		play(&"wave_start"))
	SignalBus.station_started.connect(func(_index: int, _points: int) -> void:
		play(&"station_start"))
	SignalBus.station_cleared.connect(func(_index: int) -> void:
		play(&"victory"))
	SignalBus.station_failed.connect(func(_index: int) -> void:
		play(&"defeat"))
	SignalBus.run_started.connect(func() -> void:
		play(&"run_start"))
	# 被拒：费用不足与购买失败用同一个音，玩家听到的都是「不行」
	SignalBus.fee_insufficient.connect(func(_required: int, _current: int) -> void:
		play(&"denied"))
	SignalBus.purchase_failed.connect(func(_reason: StringName, _cost: int, _balance: int) -> void:
		play(&"denied"))
	# 商店与牌
	SignalBus.shop_opened.connect(func(_index: int) -> void:
		play(&"shop_open"))
	SignalBus.upgrade_purchased.connect(func(_id: StringName, _tier: int) -> void:
		play(&"upgrade"))
	SignalBus.card_added.connect(func(_id: StringName) -> void:
		play(&"card"))


## 缺素材时汇总说一次。逐条报错会把控制台刷满，也会让人误以为是代码问题。
func _warn_missing() -> void:
	if _missing.is_empty():
		return
	push_warning("AudioFeedback: 缺 %d 个音效文件（%s），这些事件暂时没有声音。把同名文件放进 %s 即可生效，不用改代码" % [
		_missing.size(), ", ".join(_missing), SOUND_DIR,
	])


# ---------------------------------------------------------------- 对外接口


## 播一个音效。返回是否真的播了。
##
## volume_db 不传时用 VOLUME_DB 里的值；传了就用传的。
## 用 NAN 当「没传」的标记，而不是用一个哨兵数值——哨兵会被真实音量撞上。
func play(key: StringName, volume_db: float = NAN) -> bool:
	if not _enabled:
		return false
	var stream: AudioStream = _streams.get(key)
	if stream == null:
		# 没素材是当前常态，这里不 push_error：每次点击都红一行会把真正的错埋掉。
		return false
	if _is_cooling_down(key):
		return false
	var db := volume_db
	if is_nan(db):
		db = float(VOLUME_DB.get(key, 0.0))
	if Audio == null or not Audio.has_method("play_sfx"):
		push_error("AudioFeedback: Audio autoload 不可用，音效未播放")
		return false
	Audio.play_sfx(stream, db)
	_last_played[key] = Time.get_ticks_msec()
	return true


## 运行期替换某个键的音效。给两处用：探针塞合成音、将来做「音效试听」。
func register_sound(key: StringName, stream: AudioStream) -> void:
	if stream == null:
		push_error("AudioFeedback.register_sound: stream 为空，键 %s 未登记" % key)
		return
	_streams[key] = stream
	var idx := _missing.find(String(key))
	if idx >= 0:
		_missing.remove_at(idx)


## 这个键现在有没有可播的音效。设置界面用它把「没素材」的项灰掉。
func has_sound(key: StringName) -> bool:
	return _streams.has(key)


## 还缺哪些音效文件。给探针与将来的设置界面用。
func missing_keys() -> PackedStringArray:
	return _missing.duplicate()


## 总开关。关掉后所有 play() 直接返回 false，已加载的流不释放。
func set_enabled(on: bool) -> void:
	_enabled = on


func is_enabled() -> bool:
	return _enabled


# ---------------------------------------------------------------- 内部


func _is_cooling_down(key: StringName) -> bool:
	var cooldown := float(COOLDOWN.get(key, DEFAULT_COOLDOWN))
	if cooldown <= 0.0:
		return false
	var last := int(_last_played.get(key, -1000000))
	return (Time.get_ticks_msec() - last) < int(cooldown * 1000.0)
