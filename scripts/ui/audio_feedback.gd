extends Node
## 事件 → 音效接线层。
##
## 为什么单独一层，而不是让各界面自己播：
## 1. Audio（scripts/core/audio.gd）只负责「怎么播」，它不知道游戏里发生了什么；
## 2. 如果每个界面自己播，「击杀音」就会散落在 HUD、塔牌栏、结算面板里各写一遍，
##    改一次音量要改五处。集中在这里一张表，加一个音效 = 加一行。
##
## ## 命名以 docs/音效需求清单.md 为准
##
## 唯一口径是那份清单：**文件名 = 清单 ID 的小写形式，连字符换成下划线**。
##   SFX-BUILD-03 → res://assets/audio/sfx/sfx_build_03.wav
##   BGM-01       → res://assets/audio/bgm/bgm_01.ogg
## 变体加 _v2 / _v3（最多三个），加载时全部读进来、播放时随机挑一个。
##
## 这条规则是清单作者定的，理由是「音频同学和程序不在一台机器上，
## 语义名必然出现我以为 die、他写成 death」——ID 即文件名，缺件一眼可见。
## 代码里保留 SFX-BUILD-03 这种可 grep 的写法，落盘时才转成小写下划线。
##
## 缺文件时**不报错、不崩**：启动时汇总警告一次，之后的 play() 静默返回 false。
## 音频把文件按 ID 放进目录即可发声，不用改代码——这条一直被用到：
## 截至 2026-12-06 已到 47 个音效 + 4 首 BGM，中间每一批都是「只放文件、不改代码」接进来的。

const SFX_DIR := "res://assets/audio/sfx/"
const BGM_DIR := "res://assets/audio/bgm/"
## 同一个 ID 尝试的扩展名顺序。清单要求 SFX 用 WAV、BGM 用 OGG，
## 但超过 2 秒的表现型音效清单允许用 OGG，所以三个后缀都试一遍。
const SOUND_EXTS: Array[String] = [".wav", ".ogg", ".mp3"]
## 清单允许最多三个变体：无后缀、_v2、_v3。
const VARIANT_SUFFIXES: Array[String] = ["", "_v2", "_v3"]

## 循环环境床：加载时把流标记为线性循环。一次性音效（含 AMB-02 警报）不在此列。
const AMB_LOOP: Array[StringName] = [&"SFX-AMB-01", &"SFX-AMB-03"]

## ---------------------------------------------------------------- 音量表
##
## 键 = 清单 ID，值 = 播放时的 dB。清单第 13 节要求「峰值统一 -6dB 左右，
## 代码里再按场景调」，所以这里默认 -6，只对清单里明确写了音量的条目下调。
## 表里有、磁盘上没有 = 这条还没交素材，不是错误。
const SFX_DB := {
	# --- 界面（11）---
	&"SFX-UI-01": -10.0,  # 通用点击，底噪级
	&"SFX-UI-02": -12.0,  # 悬停，清单写 -12dB
	&"SFX-UI-03": -6.0,   # 主菜单开始，比其他点击「重」
	&"SFX-UI-04": -8.0,   # 返回 / 关闭
	&"SFX-UI-05": -8.0,   # 面板开
	&"SFX-UI-06": -8.0,   # 面板关
	&"SFX-UI-07": -10.0,  # 选项切换
	&"SFX-UI-08": -7.0,   # 确认决定
	&"SFX-UI-09": -9.0,   # 禁用点击
	&"SFX-UI-10": -7.0,   # 暂停：时间「收紧」
	&"SFX-UI-11": -7.0,   # 继续：时间「放开」，与 UI-10 互为反演
	# --- 经济（10）---
	&"SFX-ECO-01": -18.0, # 被动产费，一秒一次，必须极轻
	&"SFX-ECO-02": -9.0,  # 击杀奖励到账
	&"SFX-ECO-03": -9.0,  # 拆塔退款
	&"SFX-ECO-04": -7.0,  # 费用不足
	&"SFX-ECO-05": -5.0,  # 代币结算到账
	&"SFX-ECO-06": -7.0,  # 买牌成功
	&"SFX-ECO-07": -7.0,  # 购买失败
	&"SFX-ECO-08": -8.0,  # 商店 reroll
	&"SFX-ECO-09": -6.0,  # 升级购买
	&"SFX-ECO-10": -8.0,  # 卖牌 / 弃牌
	# --- 建造（7）---
	&"SFX-BUILD-01": -10.0,
	&"SFX-BUILD-02": -6.0,  # 放置非法，要与红色高亮同时
	&"SFX-BUILD-03": -6.0,  # 建 A 射线塔
	&"SFX-BUILD-04": -6.0,  # 建 B 阻挡塔
	&"SFX-BUILD-05": -6.0,  # 建 C 范围塔
	&"SFX-BUILD-06": -6.0,  # 拆塔
	&"SFX-BUILD-07": -9.0,  # 点已占用塔位
	# --- 战斗（11）---
	&"SFX-CBT-01": -10.0, # 塔 A 开火，清单要求 -8dB 以下
	&"SFX-CBT-02": -6.0,  # 塔 C 爆发
	&"SFX-CBT-03": -9.0,  # 塔 B 被撞
	&"SFX-CBT-04": -4.0,  # 塔被摧毁，允许盖过其他
	&"SFX-CBT-05": -14.0, # 敌人受击，极轻
	&"SFX-CBT-06": -7.0,  # 敌 A 死亡
	&"SFX-CBT-07": -7.0,  # 敌 B 死亡
	&"SFX-CBT-08": -7.0,  # 敌 C 死亡
	&"SFX-CBT-09": -3.0,  # 敌人抵达基地，清单要求「最疼」
	&"SFX-CBT-10": -8.0,  # 隐身敌出现
	&"SFX-CBT-11": -9.0,  # 远程敌开火
	# --- 技能（10）---
	&"SFX-SKL-01": -6.0,
	&"SFX-SKL-02": -6.0,
	&"SFX-SKL-03": -6.0,
	&"SFX-SKL-04": -8.0,  # 修理，持续期还要再压
	&"SFX-SKL-05": -6.0,
	&"SFX-SKL-06": -6.0,
	&"SFX-SKL-07": -7.0,
	&"SFX-SKL-08": -9.0,
	&"SFX-SKL-09": -9.0,
	&"SFX-SKL-10": -12.0,
	# --- 商店（2）---
	&"SFX-SHOP-01": -6.0,
	&"SFX-SHOP-02": -6.0,
	# --- 流程（3）---
	&"SFX-FLOW-01": -5.0,
	&"SFX-FLOW-02": -6.0,
	&"SFX-FLOW-03": -12.0, # 教程翻页，清单写 -12dB
	# --- 波次与环境（7 条 SFX + 3 条 AMB 中的 2 条）---
	&"SFX-WAVE-01": -4.0,  # 开战哨
	&"SFX-WAVE-02": -6.0,
	&"SFX-WAVE-03": -7.0,
	&"SFX-WAVE-04": -4.0,  # 本关胜利动机
	&"SFX-WAVE-05": -4.0,  # 本关失败动机
	&"SFX-WAVE-06": -5.0,
	&"SFX-WAVE-07": -5.0,
	&"SFX-AMB-01": -20.0, # 环境底噪，清单写 -20dB
	&"SFX-AMB-02": -8.0,  # 基地警报
	&"SFX-AMB-03": -14.0, # 主菜单底噪
}

## BGM 单独一张表：清单不给 dB（那是曲子本身的响度），这里统一压到 -12，
## 让它稳定地待在音效下面；设置界面拉 BGM 总线时再整体加减。
## 五首的用途（2026-12-06 音效负责人交付后定的）：
##   BGM-01 主菜单 / BGM-02 选牌组·结算·商店 / BGM-03 战斗 / BGM-04 Boss 战 /
##   BGM-05 通关片尾。
## BGM-04 原先登记给结算与商店、素材始终没到，那两屏并进了 BGM-02；
## 22:40 起这个编号改给最终 Boss（《Boss BGM1.m4a》转出），
## 原来那首最终 Boss 曲 BGM-05 则挪去做通关字幕。
const BGM_DB := {
	&"BGM-01": -12.0,  # 主菜单
	&"BGM-02": -12.0,  # 选牌组 / 结算 / 商店
	&"BGM-03": -12.0,  # 战斗 / 战前情报（前三站）
	&"BGM-04": -12.0,  # 最终 Boss 战（第 4 站）
	&"BGM-05": -12.0,  # 通关片尾
}

## ---------------------------------------------------------------- 节流与随机
##
## 没有节流，一波敌人同时死会瞬间占满 8 路音效池（Audio.SFX_POOL_SIZE），
## 把建造、购买这些更该被听见的挤掉。
const DEFAULT_COOLDOWN := 0.03

## 清单第 13 节「高频重复的至少 3 个变体 + 播放端随机 pitch」。
## 这里给需要抖动的那几条一个幅度；不在表里 = 原调播放。
const PITCH_SPREAD := {
	&"SFX-CBT-01": 0.06,  # 塔 A 开火，一秒一击、多塔齐射
	&"SFX-CBT-05": 0.05,  # 敌人受击
	&"SFX-CBT-06": 0.05,  # 敌 A 死亡
	&"SFX-UI-01": 0.04,   # 通用点击
	&"SFX-ECO-01": 0.04,  # 被动产费
}

## 个别条目的冷却单独放宽。
const COOLDOWN := {
	&"SFX-CBT-01": 0.10,  # 塔 A 一秒一击，多塔同时开火时别叠成一坨
	&"SFX-CBT-05": 0.05,  # 敌人受击极高频
	&"SFX-CBT-06": 0.06,
	&"SFX-ECO-01": 0.80,  # 基地一秒产一次费，太快会变成节拍器
	&"SFX-ECO-02": 0.05,
	&"SFX-UI-01": 0.04,
	&"SFX-AMB-02": 3.00,  # 清单要求警戒音 ≥3s 节流
}

## 临时复用映射：缺素材的 ID → 已有素材 ID。
##
## 截止前来不及补的短音效，先借听感最接近的已有音效占位；播放时仍用
## 缺失 ID 自己的音量 / 冷却 / 音调抖动（SFX_DB / COOLDOWN / PITCH_SPREAD），
## 不会套用被复用那条的参数。这里只是「借一个声音样本」，不是新素材。
## 循环环境音（AMB-01/03）不做映射：一次性短音铺成循环底噪会反复重播，
## 听感比静默更差；AMB-02 基地警报也留空，避免和 CBT-09 破口响成一样。
const SFX_ALIAS := {
	&"SFX-BUILD-01": &"SFX-UI-07",   # 进建造模式（轻选中）← 选项切换
	# 点已占用塔位要 0.1s（清单第 176 行附近写的「定位提示，不是确认音」同族）。
	# 原来借 SFX-UI-09，而那是一条精确 2.00 秒的 mp3——把一个「第二下点击」
	# 拖成两秒长音，比不响更干扰。改借 UI-07（实测 0.10 秒）。
	&"SFX-BUILD-07": &"SFX-UI-07",   # 点已占用塔位（软拒绝）← 选项切换
	&"SFX-ECO-03":   &"SFX-ECO-10",  # 拆塔退款（回收）← 卖牌/弃牌回收
	&"SFX-CBT-03":   &"SFX-CBT-05",  # 敌撞阻挡塔（钝响）← 敌人受击
	&"SFX-CBT-10":   &"SFX-WAVE-01", # 隐身敌出现（低频告警）← 开战哨
	&"SFX-CBT-11":   &"SFX-CBT-01",  # 远程敌开火（发射声）← 塔 A 开火
	&"SFX-SKL-06":   &"SFX-SKL-05",  # 毒气地块落成 ← 冰冻地块落成
	&"SFX-SKL-08":   &"SFX-UI-06",   # 技能时效结束（回落）← 面板关
	&"SFX-SKL-09":   &"SFX-UI-07",   # 拖起技能牌 ← 选卡
	&"SFX-SKL-10":   &"SFX-UI-02",   # 落点预览（轻提示）← 悬停
	&"SFX-FLOW-03":  &"SFX-UI-02",   # 教程翻页（极轻）← 悬停
	# 一波清空要 0.4s「短暂喘息、偏空灵」。原来借 WAVE-04（实测 2.497 秒），
	# 两者差 6 倍：一波清空只是「喘口气」，本关胜利才是 2 秒级的长动机，
	# 借错的后果是每清一波都像提前通关。改借 SKL-01（实测 0.40 秒，上扬、留白）。
	&"SFX-WAVE-03":  &"SFX-SKL-01",  # 一波清空（短动机）← 技能落成的上扬尾音
	&"SFX-WAVE-06":  &"SFX-WAVE-01", # 最后一波警报 ← 开战哨
	&"SFX-WAVE-07":  &"SFX-FLOW-01", # 关门进下一关（过场）← 一局出征
}

## 技能牌 card_id → 施放音。card_id 取自 data/cards/cards.json，
## 不是自造的名字（那边 P2 已经定死：skill_attack_up 等）。
const TOWER_SKILL_SFX := {
	&"skill_attack_up": &"SFX-SKL-01",
	&"skill_range_up": &"SFX-SKL-02",
	&"skill_berserk": &"SFX-SKL-03",
	&"skill_repair": &"SFX-SKL-04",
}
const CELL_SKILL_SFX := {
	&"skill_freeze": &"SFX-SKL-05",
	&"skill_poison": &"SFX-SKL-06",
}
## 塔类型 → 建造音。signal 的 tower_type 就是 "A"/"B"/"C"。
const TOWER_BUILD_SFX := {
	&"A": &"SFX-BUILD-03",
	&"B": &"SFX-BUILD-04",
	&"C": &"SFX-BUILD-05",
}
## 敌人类型 → 死亡音。**注意**：SignalBus.enemy_killed 只给 enemy_id（实例 id），
## 不带类型，所以这条默认走 A 的音（见 _on_enemy_killed 的注释）。
const ENEMY_DEATH_SFX := {
	&"A": &"SFX-CBT-06",
	&"B": &"SFX-CBT-07",
	&"C": &"SFX-CBT-08",
}

## ID → 已加载的变体数组（至少一个才进表）。缺文件的 ID 不在里面。
var _streams: Dictionary = {}
## 已经真的响过的 ID。用来回答「哪些素材放进来了、却一次都没响」——
## 那种情况下「缺 N 条」的警告是干净的，但玩家耳朵里少了一大块，
## 而且不会有任何报错提示你少在哪。
var _played: Dictionary = {}
## 按 SFX_ALIAS 借来的 ID（它们自己没有素材文件）。报表要能把这两种分开，
## 否则会把「借来的」也算成「有素材没响」，冤枉一堆本来就该等素材的条。
var _aliased: Dictionary = {}
## 已经登记但磁盘上缺文件的 ID，启动时汇总警告一次。
var _missing: PackedStringArray = []
## 已加载的 BGM：ID → AudioStream。
var _bgm: Dictionary = {}
## ID → 上次发声的毫秒时间戳，用于节流。
var _last_played: Dictionary = {}
## 当前在响的环境床 ID；空串表示没有环境床在播。
var _amb_id: StringName = &""
## 总开关。设置界面将来接这里；现在没有设置界面，先留着接口。
var _enabled := true


func _ready() -> void:
	# 暂停时也要能出声：暂停菜单里点「继续」该有一下反馈音，
	# 而默认的 PROCESS_MODE_INHERIT 会让本节点随 get_tree().paused 一起停住。
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_sfx()
	_load_bgm()
	_connect_signals()
	_warn_missing()


# ---------------------------------------------------------------- 加载

## 把 SFX_DB 里每个 ID 的音效找出来（含变体）。
## 找不到的记进 _missing，不在这里逐条报错——启动时统一说一次就够。
func _load_sfx() -> void:
	# 第一遍：加载磁盘上真实存在的素材。
	for id in SFX_DB.keys():
		var variants := _load_variants(SFX_DIR, id)
		if not variants.is_empty():
			_streams[id] = variants
	# 第二遍：缺素材的 ID 按 SFX_ALIAS 借已有样本；借不到才记进 _missing。
	# 两遍是因为被复用的目标可能排在本 ID 后面才加载。
	for id in SFX_DB.keys():
		if _streams.has(id):
			continue
		var alias: StringName = SFX_ALIAS.get(id, &"")
		if alias != &"" and _streams.has(alias):
			_streams[id] = _streams[alias].duplicate()
			_aliased[id] = true
		else:
			_missing.append(String(id))
	# 循环环境床：把采样标记为线性循环。
	for id in AMB_LOOP:
		if not _streams.has(id):
			continue
		for stream in _streams[id]:
			if stream is AudioStreamWAV:
				(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD


func _load_bgm() -> void:
	for id in BGM_DB.keys():
		var variants := _load_variants(BGM_DIR, id)
		if variants.is_empty():
			_missing.append(String(id))
		else:
			# BGM 不需要变体，取第一个。
			_bgm[id] = variants[0]


## 清单 ID → 磁盘文件名（不含扩展名）。
## SFX-BUILD-03 → sfx_build_03，BGM-01 → bgm_01。
func _file_base(id: StringName) -> String:
	return String(id).to_lower().replace("-", "_")


## 读一个 ID 的所有变体。扩展名与变体后缀的嵌套顺序是
## <base><后缀><扩展名>，即 sfx_build_03_v2.wav —— 后缀在内、扩展名在外。
func _load_variants(dir: String, id: StringName) -> Array[AudioStream]:
	var out: Array[AudioStream] = []
	var base := _file_base(id)
	for suffix in VARIANT_SUFFIXES:
		for ext in SOUND_EXTS:
			var path := "%s%s%s%s" % [dir, base, suffix, ext]
			if not ResourceLoader.exists(path):
				continue
			var res := load(path)
			if res is AudioStream:
				out.append(res as AudioStream)
			else:
				# 路径对但类型不对（比如误放了图片），这条要说清楚，
				# 否则会当成「文件没交」，白查半天。
				push_warning("AudioFeedback: %s 存在但不是 AudioStream，已跳过" % path)
			break  # 同一个后缀只取一个扩展名，避免 wav 与 ogg 同时存在时重复
	return out


func _warn_missing() -> void:
	if _missing.is_empty():
		return
	# 只汇总一条：缺素材是这两周的常态，逐条报红会把真正的错误淹掉。
	push_warning("AudioFeedback: 还缺 %d 条音频（%s …），这些事件暂时没有声音。按 docs/音效需求清单.md 的 ID 命名放进 %s 即可生效，不用改代码" % [
		_missing.size(),
		", ".join(_missing.slice(0, mini(6, _missing.size()))),
		SFX_DIR,
	])


# ---------------------------------------------------------------- 信号接线

## 清单第 2 节「事件 → 音效映射总表」的代码版，一屏看完。
##
## 刻意不接的信号（清单也标了「静默」，理由不是漏了）：
##   fee_changed     —— 逐帧刷新用，接了会和 fee_gained / fee_spent 双响
##   tokens_changed  —— 结算面板一次性用 SFX-ECO-05，逐帧变动会刷屏
##   deck_changed    —— 批量重绘，一次可能刷 5 张牌
##   fee_spent       —— 建造扣费已经由 tower_built 出声；升级由 upgrade_purchased 出声
##   base_points_changed 常规静默，只在 ≤30% 时响警报（见 _on_base_points_changed）
func _connect_signals() -> void:
	# --- 经济（P2 发）---
	SignalBus.fee_gained.connect(_on_fee_gained)
	SignalBus.fee_insufficient.connect(_on_fee_insufficient)
	SignalBus.purchase_failed.connect(_on_purchase_failed)
	SignalBus.base_points_changed.connect(_on_base_points_changed)
	SignalBus.station_settled.connect(_on_station_settled)
	# --- 关卡与波次（P1 发）---
	SignalBus.station_started.connect(_on_station_started)
	SignalBus.station_cleared.connect(_on_station_cleared)
	SignalBus.station_failed.connect(_on_station_failed)
	SignalBus.wave_started.connect(_on_wave_started)
	SignalBus.enemy_killed.connect(_on_enemy_killed)
	SignalBus.tower_built.connect(_on_tower_built)
	SignalBus.tower_sold.connect(_on_tower_sold)
	SignalBus.base_lost.connect(_on_base_lost)
	# --- 牌与商店（P2 发）---
	SignalBus.card_added.connect(_on_card_added)
	SignalBus.card_removed.connect(_on_card_removed)
	SignalBus.tower_unlocked.connect(_on_tower_unlocked)
	SignalBus.shop_opened.connect(_on_shop_opened)
	SignalBus.shop_closed.connect(_on_shop_closed)
	SignalBus.shop_offer_changed.connect(_on_shop_offer_changed)
	SignalBus.upgrade_purchased.connect(_on_upgrade_purchased)
	# --- 技能牌（P2 请求 → P1 施加）---
	SignalBus.tower_skill_requested.connect(_on_tower_skill_requested)
	SignalBus.cell_skill_requested.connect(_on_cell_skill_requested)
	SignalBus.skill_request_rejected.connect(_on_skill_request_rejected)
	# --- 流程 ---
	SignalBus.run_started.connect(_on_run_started)


# ---------------------------------------------------------------- 播放接口

## 播一个音效。返回「是不是真的响了」。
##
## 缺素材、冷却中、总开关关着，都返回 false 而不报错：
## 这三件事在接下来两周里是常态，逐条 push_error 只会让真正的错误看不见。
## volume_db 传 NAN 表示「用表里的默认值」——不用 -1.0 之类的哨兵，
## 因为哨兵会撞上一个合法的音量。
func play(id: StringName, volume_db: float = NAN, pitch_scale: float = 1.0) -> bool:
	if not _enabled:
		return false
	var variants: Array = _streams.get(id, [])
	if variants.is_empty():
		return false
	if _is_cooling_down(id):
		return false
	var stream: AudioStream = variants[randi() % variants.size()]
	var db: float = volume_db if not is_nan(volume_db) else float(SFX_DB.get(id, -6.0))
	# 清单第 13 节：高频音播放端随机 pitch，否则同一个采样连着响会听成卡带。
	var spread: float = float(PITCH_SPREAD.get(id, 0.0))
	if spread > 0.0:
		pitch_scale *= randf_range(1.0 - spread, 1.0 + spread)
	if not Audio.has_method("play_sfx"):
		push_error("AudioFeedback: Audio autoload 不可用，音效未播放")
		return false
	# Audio.play_sfx 的第三个参数是 pitch，是我这轮加的可选参数（默认 1.0），
	# 老调用点传两个参数照样工作。
	Audio.play_sfx(stream, db, pitch_scale)
	_last_played[id] = Time.get_ticks_msec()
	_played[id] = true
	return true


## 播 BGM。切场景时由 Flow 调。
func play_bgm(id: StringName, volume_db: float = NAN) -> bool:
	var stream: AudioStream = _bgm.get(id, null)
	if stream == null:
		return false
	var db: float = volume_db if not is_nan(volume_db) else float(BGM_DB.get(id, -12.0))
	Audio.play_bgm(stream, db)
	return true


func stop_bgm(fade_time: float = 0.6) -> void:
	Audio.stop_bgm(fade_time)


## 播环境循环床（战场/主菜单底噪）。由 Flow 按界面切换调用。
## 同一首重复调用不会重头再来：判重在 Audio 层做。
func play_ambient(id: StringName) -> bool:
	if not _enabled:
		return false
	var variants: Array = _streams.get(id, [])
	if variants.is_empty():
		return false
	var stream: AudioStream = variants[0]
	var db: float = float(SFX_DB.get(id, -12.0))
	Audio.play_ambient(stream, db)
	_amb_id = id
	return true


## 停掉环境床。
func stop_ambient() -> void:
	_amb_id = &""
	Audio.stop_ambient()


func _is_cooling_down(id: StringName) -> bool:
	var cooldown := float(COOLDOWN.get(id, DEFAULT_COOLDOWN))
	var last := int(_last_played.get(id, -1000000))
	return (Time.get_ticks_msec() - last) < int(cooldown * 1000.0)


# ---------------------------------------------------------------- 信号处理
##
## 参数一律加下划线前缀不用：能读状态就别读参数（P2 的 GameState 是唯一真相），
## 但这里没有状态可读——音效只关心「发生了」，所以只用参数分流。


func _on_fee_gained(_amount: int, reason: StringName) -> void:
	# 三种来源必须听感可区分（清单要求），所以按 reason 分开。
	match reason:
		&"passive":
			play(&"SFX-ECO-01")
		&"kill":
			play(&"SFX-ECO-02")
		&"refund":
			play(&"SFX-ECO-03")
		_:
			# 将来 P2 加新的 reason，这里不会崩，只是暂时没声音。
			pass


func _on_fee_insufficient(_required: int, _current: int) -> void:
	play(&"SFX-ECO-04")


func _on_purchase_failed(_reason: StringName, _cost: int, _balance: int) -> void:
	play(&"SFX-ECO-07")


## 基地点数：常规静默，只在掉到 30% 以下时响警报。
## 每掉一点都响会炸耳朵（清单原话），所以这里必须判比例而不是无条件播。
func _on_base_points_changed(value: int, total: int) -> void:
	if total <= 0:
		return
	if float(value) / float(total) <= 0.3:
		play(&"SFX-AMB-02")


func _on_station_settled(_station_index: int, _tokens_gained: int) -> void:
	play(&"SFX-ECO-05")


func _on_station_started(_station_index: int, _base_points: int) -> void:
	play(&"SFX-WAVE-01")


func _on_station_cleared(_station_index: int) -> void:
	play(&"SFX-WAVE-04")


func _on_station_failed(_station_index: int) -> void:
	play(&"SFX-WAVE-05")


## 波次越靠后 pitch 越高（清单：第 5 波高 2–3 半音）。
## wave_index 是 0 起（见 scripts/ui/hud/hud.gd 的 WAVE_IS_ZERO_BASED），
## 所以第 5 波 = index 4，用 0.03/波 的斜率大约 1.12 倍，接近 2 个半音。
func _on_wave_started(wave_index: int) -> void:
	var semitones := minf(float(wave_index), 5.0)
	play(&"SFX-WAVE-02", NAN, 1.0 + semitones * 0.03)


## **已知缺口**：清单要求敌 A/B/C 三种死亡音分开（CBT-06/07/08），
## 但 SignalBus.enemy_killed 只给 enemy_id（实例 id）与 reward，不带类型。
## 在不改冻信号的前提下，这里只能统一播 A 的音；
## P1 若愿意，可在击杀处调 play_enemy_death(&"C") 显式指定，这条就补上了。
func _on_enemy_killed(_enemy_id: int, _reward: int) -> void:
	play_enemy_death(&"A")


## 给 P1 用：显式按类型播死亡音。类型不认识时退回 A 的音。
func play_enemy_death(enemy_type: StringName) -> bool:
	var id: StringName = ENEMY_DEATH_SFX.get(enemy_type, &"SFX-CBT-06")
	return play(id)


func _on_tower_built(_tower_id: int, tower_type: StringName) -> void:
	var id: StringName = TOWER_BUILD_SFX.get(tower_type, &"SFX-BUILD-03")
	play(id)


func _on_tower_sold(_tower_id: int, _refund: int) -> void:
	# 退款音（ECO-03）由 P2 的 fee_gained("refund") 单独发，这里只播拆塔本身。
	play(&"SFX-BUILD-06")


func _on_base_lost(_base_id: int) -> void:
	play(&"SFX-CBT-09")


func _on_card_added(_card_id: StringName) -> void:
	play(&"SFX-ECO-06")


func _on_card_removed(_card_id: StringName, _refund: int) -> void:
	play(&"SFX-ECO-10")


func _on_tower_unlocked(_tower_type: StringName) -> void:
	play(&"SFX-FLOW-02")


func _on_shop_opened(_station_index: int) -> void:
	play(&"SFX-SHOP-01")


func _on_shop_closed() -> void:
	play(&"SFX-SHOP-02")


func _on_shop_offer_changed(_offers: Array) -> void:
	play(&"SFX-ECO-08")


func _on_upgrade_purchased(_upgrade_id: StringName, _tier: int) -> void:
	play(&"SFX-ECO-09")


## 技能牌落到塔上。按 card_id 分流，不在代码里判断效果强弱。
func _on_tower_skill_requested(card_id: StringName, _tower_id: int) -> void:
	var id: StringName = TOWER_SKILL_SFX.get(card_id, &"")
	if id != &"":
		play(id)


## 地块技能落到格子上。
func _on_cell_skill_requested(card_id: StringName, _cell: Vector2i) -> void:
	var id: StringName = CELL_SKILL_SFX.get(card_id, &"")
	if id != &"":
		play(id)


func _on_skill_request_rejected(_card_id: StringName, _reason: StringName) -> void:
	play(&"SFX-SKL-07")


func _on_run_started() -> void:
	play(&"SFX-FLOW-01")


# ---------------------------------------------------------------- 给界面用的接口
##
## 清单第 2.5 节那 12 条「非信号类事件」没有对应信号，由界面自己调。
## 这些是 P3 范围内的场景（主菜单、选牌组、暂停、教程、结算、战前情报），
## 所以不假装它们会自己响。

## 通用按钮音。按钮按下时调 play(&"SFX-UI-01") 即可。
func play_click() -> bool:
	return play(&"SFX-UI-01")


## 自动给一棵子树里的所有按钮接上点击音（清单 2.5 节「按钮点击 → SFX-UI-01」）。
##
## 为什么用遍历而不是在每个界面里逐个连：P3 现在有 6 个界面、二十多个按钮，
## 逐个连的话「新加一个按钮忘了配声音」会一直发生，而且没人会发现——
## 少一个点击音不会报错。遍历一次就永不遗漏。
##
## 已经在别的脚本里连过 pressed 的按钮不会被重复接线（用 metadata 打标记），
## 所以界面自己写的声音（比如「开始游戏」用更重的 SFX-UI-03）不会被覆盖：
## 那些按钮只要在 _ready 里先自己连、再调本函数即可。
func wire_buttons(root: Node) -> int:
	var wired := 0
	for node in _all_buttons(root):
		var button := node as BaseButton
		if button == null:
			continue
		if button.has_meta(&"_audio_wired"):
			continue
		button.set_meta(&"_audio_wired", true)
		# 用带 bind 的回调而不是 lambda：lambda 捕获 button 会让按钮无法被释放。
		button.pressed.connect(_on_any_button_pressed.bind(button))
		# 悬停音（清单 2.5 节「鼠标悬停 → SFX-UI-02」）。
		# 和点击音一起在这里接，理由同上：界面会越加越多，漏一个不会报错、也没人发现。
		# 用 timer 隔一下而不是直接播：鼠标划过一排按钮时 mouse_entered 会连着触发好几次，
		# 0.06 秒内只响第一下，听感上是「划过」而不是「一串连珠炮」。
		button.mouse_entered.connect(_on_any_button_hovered.bind(button))
		wired += 1
	return wired


## 鼠标移进按钮。灰按钮不响——它按也按不动，响一下只会让人以为能点。
func _on_any_button_hovered(button: BaseButton) -> void:
	if button.disabled:
		return
	play_hover()


## 悬停音。冷却由 play() 按 PITCH_SPREAD / COOLDOWN 表统一管，
## 这里不另写计时器：两套节流并存时，改一处忘另一处就会露馅。
func play_hover() -> bool:
	return play(&"SFX-UI-02")


func _all_buttons(root: Node) -> Array[Node]:
	var out: Array[Node] = []
	if root is BaseButton:
		out.append(root)
	for child in root.get_children():
		out.append_array(_all_buttons(child))
	return out


## 任何按钮被按下时的默认音。
## 灰按钮（disabled）根本不会发 pressed，所以「禁用点击音」不在这里，
## 那种情况要界面显式调 play_denied_ui()——清单里也是分开的两条。
func _on_any_button_pressed(button: BaseButton) -> void:
	# 「开始游戏」这类更重的按钮自带 SFX-UI-03，别再叠一层通用点击音。
	if button.has_meta(&"_audio_skip_click"):
		return
	play_click()


## 面板开 / 关。暂停、战前情报、教程浮层共用。
func play_panel_open() -> bool:
	return play(&"SFX-UI-05")


func play_panel_close() -> bool:
	return play(&"SFX-UI-06")


## 选项切换 / 选中（选牌组四选一、商店分页）。
func play_select() -> bool:
	return play(&"SFX-UI-07")


## 确认决定（选牌组「确认开局」）。
func play_confirm() -> bool:
	return play(&"SFX-UI-08")


## 灰按钮 / 买不起的卡。
func play_denied_ui() -> bool:
	return play(&"SFX-UI-09")


func play_tutorial_step() -> bool:
	return play(&"SFX-FLOW-03")


## 给调试与探针用：本机到底加载到了多少条。
func loaded_sfx_count() -> int:
	return _streams.size()


func loaded_bgm_count() -> int:
	return _bgm.size()


## 缺哪些 ID。返回副本，调用方改不动内部状态。
func missing_ids() -> PackedStringArray:
	return _missing.duplicate()


## 有真实素材文件、但这一局从头到尾一次都没响过的 ID。
##
## 为什么单独报这一项：素材到位之后「还缺 N 条」会变干净，
## 但**没接上触发点的音效是静默缺失**——放文件的人以为做好了，
## 玩家听不到，控制台也没有任何提示。这份清单就是那种情况的唯一提示。
##
## 借来的（SFX_ALIAS 里的）不算在内：它们本来就没有自己的素材，
## 报进「有素材没响」只会把真正的问题淹掉。
func unused_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for id in _streams.keys():
		if _played.has(id) or _aliased.has(id):
			continue
		out.append(String(id))
	return out


## 借了谁的声音。给「音效落盘对照表」的排查用，一眼看出哪几条不是自己的素材。
func alias_map() -> Dictionary:
	return _aliased.duplicate()


## 某个 ID 是否可用（探针与设置界面用）。
func has_sound(id: StringName) -> bool:
	return _streams.has(id)


func set_enabled(on: bool) -> void:
	_enabled = on


func is_enabled() -> bool:
	return _enabled
