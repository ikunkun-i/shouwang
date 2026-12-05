extends Node
## 用户设置（目前只有音量）。挂在 Flow 下，不新增 autoload。
##
## 为什么单独一个节点而不是塞进 GameState：GameState 是对局状态，每局 reset_run()
## 会被清零，而音量是「跨局、跨进程」的用户偏好。两者生命周期完全不同，
## 混在一起会出现「打到一半重开，音量被重置」这种荒谬现象。
##
## 为什么不是单例而挂在 Flow 下：项目约定不新增 autoload（见对接需求第二节）。
## 挂 Flow 下的代价只是「要 Flow 还活着」，它本来就是全程常驻的流程推进器。
##
## 分工：本节点只管「当前值是多少 / 存哪儿 / 怎么换算成分贝」，
## 面板只管「把值画出来 / 把拖动转换成新值」。面板不碰 ConfigFile，
## 本节点也不碰任何控件——这样将来加「全屏开关」时只改本节点和一个新面板，
## 已有的音量代码一行都不用动。

## 存档路径与键名。集中写成常量：将来若要把 user:// 改成别的目录，
## 或者要迁移旧格式，只改这里一处。
const SAVE_PATH := "user://settings.cfg"
const SECTION := "audio"
const KEY_BGM := "bgm_volume"
const KEY_SFX := "sfx_volume"

## 音量对外一律 0–100 的整数百分比。存盘存的也是百分比而不是分贝：
## 分贝是给引擎看的实现细节，玩家看到的、将来要调的（比如「菜单里显示的 80%」）
## 都是百分比，存百分比才不会出现「改了换算公式，存档语义就变了」。
const MIN_PERCENT := 0
const MAX_PERCENT := 100
const DEFAULT_PERCENT := 80

## 0% 时喂给总线的分贝值。真正的 0dB 是「原始音量」不是「静音」，
## 所以 0% 必须映射到一个足够低的值（-60dB 在 16 bit 下已经低于可听阈），
## 不能直接 return 0.0，否则拉到 0 反而最大声。
const MUTE_DB := -60.0

var _bgm_percent: int = DEFAULT_PERCENT
var _sfx_percent: int = DEFAULT_PERCENT


func _ready() -> void:
	# 即使游戏暂停，设置也该能改（从暂停面板打开时树是 paused 的）。
	# 本节点自己不跑 _process、也不收输入，设不设 ALWAYS 其实都一样，
	# 但那行是给将来加「设置里试听一段淡入淡出」留的位置，且表意明确。
	process_mode = Node.PROCESS_MODE_ALWAYS

	_load_from_disk()
	_apply_all()


# ---------------------------------------------------------------- 对外读写


## 当前音乐音量（0–100）。
func bgm_percent() -> int:
	return _bgm_percent


## 当前音效音量（0–100）。
func sfx_percent() -> int:
	return _sfx_percent


## 改音乐音量。只改总线、不写盘 —— 写盘由面板在「松手」时调 save()。
## 拖滑条会连续触发 value_changed，如果这里顺手存盘，
## 拖一次就是几十次磁盘写，低配机上会明显卡。
func set_bgm_percent(percent: int) -> void:
	var v := clampi(percent, MIN_PERCENT, MAX_PERCENT)
	if v == _bgm_percent:
		return
	_bgm_percent = v
	_apply_bus(Audio.BUS_BGM, v)


## 改音效音量。同上，只改总线不写盘。
func set_sfx_percent(percent: int) -> void:
	var v := clampi(percent, MIN_PERCENT, MAX_PERCENT)
	if v == _sfx_percent:
		return
	_sfx_percent = v
	_apply_bus(Audio.BUS_SFX, v)


## 把当前两项音量写盘。返回 false 表示没写成（磁盘满 / 权限不足等）。
## 失败只警告不报错：音量存不下来属于「下次启动回到默认」，不该让游戏崩。
func save() -> bool:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, KEY_BGM, _bgm_percent)
	cfg.set_value(SECTION, KEY_SFX, _sfx_percent)
	var err := cfg.save(SAVE_PATH)
	if err != OK:
		push_warning("Settings: 设置保存失败（错误码 %d），本次改动只在本次运行内有效" % err)
		return false
	return true


## 百分比 → 分贝。0% 给 MUTE_DB，其余按 linear_to_db 换算。
## linear_to_db 的输入是「线性增益倍数」不是「百分比」，
## 所以必须先 /100 归一，否则 80 会被当成 80 倍增益（+38dB，震聋）。
func percent_to_db(percent: int) -> float:
	var v := clampf(float(percent) / 100.0, 0.0, 1.0)
	if v <= 0.0:
		return MUTE_DB
	return linear_to_db(v)


# ---------------------------------------------------------------- 内部


## 启动时读盘并应用。缺文件 = 第一次运行，用默认值，不报错。
func _load_from_disk() -> void:
	var cfg := ConfigFile.new()
	var err := cfg.load(SAVE_PATH)
	if err == ERR_FILE_NOT_FOUND:
		# 第一次运行没有存档是正常状态，不是错误。
		return
	if err != OK:
		# 文件存在但读不了（格式坏 / 权限），退回默认值但要说一声，
		# 否则玩家会困惑「我明明调过音量，怎么又回 80%」。
		push_warning("Settings: 设置文件读取失败（错误码 %d），本次使用默认音量" % err)
		return
	_bgm_percent = _read_percent(cfg, KEY_BGM)
	_sfx_percent = _read_percent(cfg, KEY_SFX)


## 读一个 0–100 的整数字段，任何异常值都退回默认。
## 为什么要判 typeof：存档是纯文本，玩家可能手改成 "abc" 或 1e9。
## 直接 int() 会把字符串变成 0（静音），玩家会以为音量被自己关了。
func _read_percent(cfg: ConfigFile, key: String) -> int:
	var raw: Variant = cfg.get_value(SECTION, key, DEFAULT_PERCENT)
	if typeof(raw) != TYPE_INT and typeof(raw) != TYPE_FLOAT:
		push_warning("Settings: 存档字段 %s/%s 不是数字（%s），使用默认值 %d" % [
			SECTION, key, str(raw), DEFAULT_PERCENT,
		])
		return DEFAULT_PERCENT
	return clampi(int(raw), MIN_PERCENT, MAX_PERCENT)


## 把两项当前值都推到总线。
##
## 必须在 Audio._ready() 之后调用：两条总线是 Audio 在运行时补建的
## （仓库里没有 default_bus_layout.tres），总线还不存在时 set_bus_volume_db
## 会返回 false 并 push_error。autoload 顺序里 Audio 是第 3、Flow 是第 4，
## 本节点挂在 Flow 下，所以天然晚于 Audio——这条依赖靠顺序保证，不是巧合。
func _apply_all() -> void:
	_apply_bus(Audio.BUS_BGM, _bgm_percent)
	_apply_bus(Audio.BUS_SFX, _sfx_percent)


func _apply_bus(bus_name: String, percent: int) -> void:
	if Audio == null:
		# autoload 都没了就没什么可调的，静默退出即可（不该在正常流程里发生）。
		return
	Audio.set_bus_volume_db(bus_name, percent_to_db(percent))
