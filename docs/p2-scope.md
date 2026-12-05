# P2 经济域：职责与实现范围

> 依据：`docs/plan-v2.0-master.docx`（2026-11-27 拍板口径）、`docs/program-division.pdf`、`docs/team.md`。
> 冲突时的优先级：**主策划案 > 本文件 > AI 提示词**。`docs/plan-v1.0.pdf` 已作废，只作对照，不得据此实现。
> 旧《程序组分工方案》与 v2.0 的逐条差异见 `docs/division-delta-v2.md`（那份成稿依据的是 v1.0，有 8 处需要改）。
> 本文件由 P2（星辰）维护，改了字段或信号必须同步更新本文件并在群里说一句。

## 0. 一句话边界

我负责**钱、牌、买卖，以及全队唯一的状态与信号**。

- 战斗事实（塔打没打中、敌人死没死、基地被谁撞掉、波次怎么投）归 P1，我只结算奖惩、只读它的信号。
- 界面外观、主题、HUD 排版、场景流程推进归 P3；商店的**业务逻辑**归我，**视觉与控件外观**归 P3，两者以「我提供数据与方法、P3 负责摆放与样式」为界。

## 1. 要从策划案落地的规则

| 编号 | 策划案要点 | 落地位置 | 状态 |
| --- | --- | --- | --- |
| E1 | 双资源：战斗内「费用」、关间「代币」，两套不能混用 | `GameState.fee` / `GameState.tokens`、`scripts/economy/fee_system.gd` | 定稿 |
| E2 | 费用来源三条：每小关初始费用、战斗中基地定时产费、每击杀一名敌人按强度 +50/+45/+65 | `fee_system.gd`、`data/economy.json` | 定稿（数值占位） |
| E3 | 拆塔可回收费用，返还比例待定 | `fee_system.gd`、`data/economy.json > fee.sell_refund_ratio` | 比例待定 |
| E4 | 建造费用：A 100 / B 75 / C 150 | 读 `data/towers/towers.json`，不写死在代码里 | 定稿 |
| E5 | 胜利后按基地剩余点数结算代币 | `scripts/economy/settlement.gd`、`data/economy.json > settlement` | 公式占位 |
| E6 | 商店陈列 3 张塔牌 + 2 张技能牌 | `scripts/economy/shop.gd`、`data/shop/shop.json` | 定稿 |
| E7 | 商店服务：两档塔体强化（第二档更贵且更划算）、查看挑战、付费重置、出售卡牌 | 同上 | 定稿（价格占位） |
| E8 | 进入第二大关后商店价格略有上涨 | `data/shop/shop.json > price_inflation` | 曲线占位 |
| E9 | 技能牌售价一律暂定 50 代币 | `data/cards/cards.json` | 暂定 |
| E10 | 塔牌 = 解锁塔型 + 附赠一次免费建造：拿到牌就永久解锁对应塔型；用这张牌建塔会消耗牌、不扣费用，但解锁不撤回。A 是基础塔恒解锁（2026-12-03 方案 C） | `scripts/cards/card_db.gd`、`GameState.unlocked_towers` | 定稿 |
| E11 | 起始牌组三套（塔组 / 技能组 / 混合组），可跳过；跳过只给 1 种基础炮台（A） | `data/start_decks/`、`scripts/economy/shop.gd > start_run_from_deck` | 定稿 |
| E12 | 四张塔技能牌：加攻击力 / 加攻击范围 / 狂暴 / 修理 | `data/cards/cards.json`、`scripts/cards/skill_effects.gd` | 定稿 |
| E13 | 两张地块技能：冰冻 / 毒气 | 同上 | 毒气待调整 |
| E14 | 一次失败结束本轮挑战（回主菜单，不是重开本关） | `GameState.reset_run()`、P3 的 `Flow` | 定稿 |
| E15 | 随关卡推进，难度与基地数量增加，可结算代币随之增加 | `data/economy.json > stations` | 数值占位 |

### 明确不做（避免第二套实现）

- 不做「反应堆区」这类第二套产费来源。
- 不做逐塔升级：两档升级是**全局增益**（作用于全部塔）。
- 不做「用代币补费用」这类跨轨操作。
- 不做塔的攻击判定、索敌、阻挡、敌人移动：那是 P1。技能牌我只发「请求」，由 P1 施加到塔上。

## 2. 定稿 GameState 字段表

> 冻结版本：`v1 / 2026-11-28`。字段只增不改，改名等于全队返工。
> 写入者只有 P2 的四个脚本：`fee_system.gd`、`settlement.gd`、`shop.gd`、`card_db.gd`。P1 / P3 只读字段，或调用 P2 提供的公开方法。
| 字段 | 类型 | 含义 | 初始值 | 读方 |
| --- | --- | --- | --- | --- |
| `fee` | int | 战斗内可用费用 | 0 | P1 建塔、P3 HUD |
| `tokens` | int | 关间代币余额 | 0 | P3 商店、HUD |
| `station_index` | int | 当前小关序号，从 0 起 | 0 | P1 波次、P3 HUD |
| `total_stations` | int | 本轮总关数 | 5（占位） | P3 进度显示 |
| `base_points` | int | 本关基地剩余点数 | 0 | P3 HUD、`settlement.gd` |
| `base_total_points` | int | 本关基地初始总点数 | 0 | 结算比例、P3 血条 |
| `deck` | `Array[StringName]` | 当前持有的牌（塔牌 + 技能牌 id） | `[]` | P3 手牌区、`card_db.gd` |
| `unlocked_towers` | `Array[StringName]` | 已解锁塔型（"A" / "B" / "C"） | `[]` | P1 建造菜单、P3 显示 |
| `upgrades` | `Dictionary` | 已购全局升级档位：`{"damage": 1}`，0 或缺失 = 未购买 | `{}` | P1 取加成、P3 显示 |
| `enemies_killed` | int | 本关累计击杀数（结算与日志用） | 0 | P3 结算面板 |
| `towers_built` | int | 本关累计建塔数 | 0 | P3 结算面板 |
| `stations_cleared` | int | 本轮已通过的小关数 | 0 | P3 结算面板 |
| `last_station_reward` | int | 最近一次结算到账的代币数（失败为 0），供结算面板显示「本关获得 X 代币」 | 0 | P3 结算面板 |

**写入规则**：任何字段变化都要在同一帧内通过 `SignalBus` 广播对应信号；界面只监听，不自行推算。

## 3. 定稿 SignalBus 信号表

> 冻结版本：`v1 / 2026-11-28`。**只增不改**：可以新增信号，禁止改名、禁止改参数类型、禁止删除。
> 「谁发」一列里 `P2` 指本域的四个脚本。

### 3.1 资源与进度

| 信号 | 参数 | 谁发 | 谁听 | 时机 |
| --- | --- | --- | --- | --- |
| `fee_changed` | `value: int` | P2 | P1、P3 | 费用任何变化后 |
| `fee_gained` | `amount: int, reason: StringName` | P2 | P3（飘字） | 产费 / 击杀奖励 / 拆塔退款 |
| `fee_spent` | `amount: int, reason: StringName` | P2 | P3（飘字） | 建造 / 升级扣费 |
| `fee_insufficient` | `required: int, current: int` | P2 | P3（提示） | 余额不足、操作被拒 |
| `tokens_changed` | `value: int` | P2 | P3 | 代币任何变化后 |
| `base_points_changed` | `value: int, total: int` | P2 | P3（血条） | 基地点数变化后 |
| `station_started` | `station_index: int, base_points: int` | P2 | P1、P3 | 进入某一小关、状态已就绪。**注意：这条信号在战斗场景加载前就发出了**，场景 `_ready` 里请直接读 `GameState`，不要等信号 |
| `station_cleared` | `station_index: int` | P1 | P2、P3 | 基地守住了（P1 判定） |
| `station_failed` | `station_index: int` | P1 | P2、P3 | 基地被打空（P1 判定） |
| `station_settled` | `station_index: int, tokens_gained: int` | P2 | P3（结算面板） | 代币结算完成 |
| `run_started` | — | P2 | P1、P3 | 新开一局、牌组装配完成 |

### 3.2 战斗事实（P1 发，P2 只监听）

| 信号 | 参数 | 谁发 | 谁听 | 时机 |
| --- | --- | --- | --- | --- |
| `wave_started` | `wave_index: int` | P1 | P3 | 新一波开始投放 |
| `enemy_killed` | `enemy_id: int, reward: int` | P1 | P2、P3 | 敌人死亡；`reward` 传 0 时 P2 按 `data/enemies` 兜底 |
| `tower_built` | `tower_id: int, tower_type: StringName` | P1 | P2、P3 | 建塔成功（扣费已在 `Fee.try_spend` 完成） |
| `tower_sold` | `tower_id: int, refund: int` | P1 | P3 | 拆塔后通知；**退款本身由 `Fee.refund_tower()` 完成**，这条信号只用于显示，P2 不再监听它加费（否则会退两次） |
| `base_lost` | `base_id: int` | P1 | P2、P3 | 普通敌人漏到基地，扣 1 点（每基地 3 点） |
| `base_destroyed` | `base_id: int, points_lost: int` | P1 | P2、P3 | Boss 直接摧毁基地，扣光该基地剩余点数（2026-12-03 新增，只增不改） |

### 3.3 牌与商店

| 信号 | 参数 | 谁发 | 谁听 | 时机 |
| --- | --- | --- | --- | --- |
| `card_added` | `card_id: StringName` | P2 | P3 | 获得一张牌（买牌 / 起始牌组） |
| `card_removed` | `card_id: StringName, refund: int` | P2 | P3 | 卖掉或打出并消耗一张牌 |
| `deck_changed` | `cards: Array[StringName]` | P2 | P3 | 牌组整体变化后（含装配完成） |
| `tower_unlocked` | `tower_type: StringName` | P2 | P1、P3 | 塔牌生效、新塔型可用 |
| `shop_opened` | `station_index: int` | P2 | P3 | 商店开张、陈列已生成 |
| `shop_closed` | — | P2 / P3 | P2、P3 | 离开商店；P2 收到后进下一关 |
| `shop_offer_changed` | `offers: Array[Dictionary]` | P2 | P3 | 陈列首次生成或重置后 |
| `purchase_failed` | `reason: StringName, cost: int, balance: int` | P2 | P3 | 代币不足 / 槽位已售出 / 重复购买 |
| `upgrade_purchased` | `upgrade_id: StringName, tier: int` | P2 | P1、P3 | 两档升级之一购买成功 |

### 3.4 技能牌（P2 发请求，P1 施加）

| 信号 | 参数 | 谁发 | 谁听 | 时机 |
| --- | --- | --- | --- | --- |
| `tower_skill_requested` | `card_id: StringName, tower_id: int` | P2 | P1 | 技能牌拖到塔上且合法性由 P2 预检通过 |
| `cell_skill_requested` | `card_id: StringName, cell: Vector2i` | P2 | P1 | 地块技能落到格子；格子占用由 P1 校验 |
| `skill_request_rejected` | `card_id: StringName, reason: StringName` | P1 / P2 | P2、P3 | 目标非法，牌退回。P2 自己预检失败（例如对 B 塔用加攻击力）也会发这一条，所以收到时先判断牌是否还在手里，否则会出现一张变两张 |

## 4. 对外接口（P1 / P3 怎么用我）

```gdscript
# ── P1：建造 ────────────────────────────────────────────
# 推荐：把 BuildSystem 的两个 Callable 槽接到 P2 的适配器（建塔扣费 / 拆塔退款都自动处理）
# 用塔牌建塔时改调 debit_with_card：消耗牌、不扣费用（牌已经在商店用代币买过）
#   bridge.debit_with_card(card_id, stats) -> bool
const BuildEconomyBridge := preload("res://scripts/economy/build_economy_bridge.gd")
BuildEconomyBridge.attach($BuildSystem)   # 在战斗场景 _ready 里调一次

# 同时把战斗事实流接到信号总线（装塔、击杀、基地、波次、胜负）
const CombatFactsBridge := preload("res://scripts/economy/combat_facts_bridge.gd")
CombatFactsBridge.attach(battle_events)   # battle_events 是 P1 的 CombatEvents 资源

# 不接适配器、手动扣费时：
if not Fee.try_spend(tower_cost, &"build"):
    return

# ── P1：拆塔 ────────────────────────────────────────────
# 退款由 P2 算（比例是 P2 的数据，P1 不该知道）。接适配器时 P1 不需要自己调这段；
# 手动实现时先用 get_refund_amount 算，再 add_fee，最后发信号。
var refund := Fee.refund_tower(&"A")
SignalBus.tower_sold.emit(tower_id, refund)

# ── P1：全局升级加成 ────────────────────────────────────
# 塔体强化是全局增益，两项分别乘攻击、生命与攻速；未购买全 1.0（第二档 1.3）。
var m := Shop.get_tower_upgrade_multipliers()
var actual_attack := base_attack * m.attack
var actual_max_hp := base_hp * m.hp
var actual_interval := base_interval / m.attack_speed

# ── P1：击杀 / 基地 ─────────────────────────────────────
# 击杀发 enemy_killed(enemy_id, reward)；reward 传 0 时 P2 按 economy.json 兜底 +50。
# 普通敌人漏到基地发 base_lost(base_id)，P2 扣 1 点；Boss 撞基地发 base_destroyed(base_id, points_lost)，P2 扣光剩余点数。
# 注意：P1 不要自己加费、不要自己改 tokens / station_index / base_points。

# ── P1：本关开始与结束 ──────────────────────────────────
# 战斗场景 _ready 里调用一次，本关状态才就位（费用重置、产费启动、基地点数刷出）。
Settlement.begin_current_station()

# 本关结束时发（判定在 P1，结算在 P2）。
SignalBus.station_cleared.emit(GameState.station_index)
SignalBus.station_failed.emit(GameState.station_index)

# ── P1：施加技能牌效果 ──────────────────────────────────
# 数值不用自己算，调 SkillEffects（P2 提供，数据来自 data/cards/cards.json）：
var after := SkillEffects.apply_tower_skill(card_id, {
    "attack": tower.attack,
    "special_damage": tower.special_damage,   # 只有 C 塔有，没有就不要传
    "attack_interval": tower.attack_interval,
    "range_type": "ray",                      # A 塔传 ray，C 塔传 box
    "ray_width": tower.ray_width,
    "box_width": tower.box_width, "box_height": tower.box_height,
})
# after.attack / after.special_damage / after.attack_interval / after.ray_width …
# 按 after.duration 到期还原；同类增益重复施加用 SkillEffects.combine_multiplier() 取更强

# 地块技能：
SkillEffects.slow_multiplier(&"skill_freeze")     # 0.5；slow_persists_after_leave() 为 true，别自己清减速
SkillEffects.poison_profile(&"skill_poison")      # 每秒 100、持续 10 秒
SkillEffects.area_offsets(&"skill_poison")        # 相对落点的 9 个格子偏移
SkillEffects.repair_plan(&"skill_repair")         # 0.25 秒一跳、25 点、28 跳、共 700

# 目标非法（格子里有塔、塔已不存在等）时发这条，P2 会把牌退回手牌。
SignalBus.skill_request_rejected.emit(card_id, &"occupied")

# ── P3：开局、商店、界面 ────────────────────────────────
Settlement.start_run(deck_id)          # 选完牌组；跳过选择传 &""
Shop.open_shop(GameState.station_index) # 商店场景 _ready 调一次
Shop.buy_tower_card(&"tower_B")
Shop.buy_skill_card(&"skill_attack_up")
Shop.buy_upgrade(&"tower")
Shop.reroll()
Shop.sell_card(&"skill_repair")
Shop.close_shop()                      # P2 收到后推进到下一关

# 界面一律只读 GameState + 监听信号；价格用 Shop.get_price()，不要自己乘系数。

# ── P3：直接渲染的数据（不要自己解析 data/ 里的 JSON）────────────────
Cards.get_start_deck_options()   # 牌组选择界面：三套牌组 + 最后一项「跳过」
Cards.get_hand_view()           # 手牌区：按牌组顺序，含 name / kind / desc / price / owned
Shop.get_panel_state()          # 商店面板一次刷新全都要：# 一个方法返回下面五项
                                #   offers    陈列（含 sold / affordable）
                                #   upgrades  两档升级（含 current_tier / next_price / maxed）
                                #   sellable  可卖的技能牌（含 refund）
                                #   reroll_cost / can_reroll
                                #   challenge 挑战入口的占位数据
```

## 5. `data/` 文件清单

| 文件 | 内容 | 状态 |
| --- | --- | --- |
| `data/towers/towers.json` | 三种塔的攻击、生命、间隔、造价、范围 | 已有，v2.0 |
| `data/enemies/enemies.json` | 三种敌人的攻击、生命、间隔、半径、速度、奖励 | 已有，v2.0 |
| `data/waves/*.json` | 波次结构（P1 读，P2 填数值） | 已有 wave_01 |
| `data/economy.json` | 初始费用、产费节奏、拆塔比例、代币结算、各关基地点数 | 本次新增 |
| `data/cards/cards.json` | 3 张塔牌 + 6 张技能牌（4 塔技能 + 2 地块技能） | 本次新增 |
| `data/shop/shop.json` | 陈列槽位、重置费用、涨价曲线、两档升级 | 本次新增 |
| `data/start_decks/index.json` | 三套起始牌组 + 跳过选项 | 本次新增 |

单位约定沿用 `data/README.md`：格边长 30 单位，范围用格数，速度用格/秒，时间用秒。

## 6. 数值表（照抄策划案，代码里不写死）

### 6.1 三种塔（`data/towers/towers.json`）

| 塔 | 攻击力 | 生命值 | 攻击间隔 | 造价 | 基础范围 |
| --- | --- | --- | --- | --- | --- |
| A 直线输出 | 100 | 1000 | 1 秒 | 100 | 沿朝向覆盖整条单元格射线 |
| B 阻挡 | 0 | 5000 | 10 秒 | 75 | 自身所在格 |
| C 范围输出 | 1（特殊伤害 350） | 1250 | 3 秒 | 150 | 以自身格为中心 3×3 |

### 6.2 三种敌人（`data/enemies/enemies.json`）

| 敌人 | 攻击力 | 生命值 | 攻击间隔 | 攻击半径 | 移动速度 | 击杀奖励 |
| --- | --- | --- | --- | --- | --- | --- |
| A 普通 | 100 | 700 | 1.5 秒 | 1 格 | 1 格/秒 | 50 |
| B 远程 | 100 | 500 | 2 秒 | 3 格 | 1 格/秒 | 50 |
| C 隐身 | 75 | 700 | 1.5 秒 | 1 格 | 0.5 格/秒 | 50 |

### 6.3 塔技能牌（拖到塔上）

| 牌 | 合法目标 | 效果 | 持续 |
| --- | --- | --- | --- |
| 加攻击力 | 攻击力 ≥ 1，否则原路退回不生效 | 攻击力 ×1.3：A 100→130；C 面板仍 1、特殊伤害 350→455 | 25 秒 |
| 加攻击范围 | 攻击力 ≥ 1 | A 前向范围 1 格宽→3 格宽（30→90 单位），中心线与朝向不变；C 3×3→4×4 | 待定（占位 25 秒） |
| 狂暴模式 | 攻击力 ≥ 1，否则退回并取消使用 | 攻击间隔 ×0.5：A 1→0.5 秒，C 3→1.5 秒；无目标也按节奏挥空 | 15 秒 |
| 修理 | 任意存活塔 | 每 0.25 秒回 25 点，持续 7 秒，最多 28 次共 700 点；回到初始生命值或上限即停 | 7 秒 |

### 6.4 地块技能牌（拖到格子）

| 牌 | 落点限制 | 效果 | 持续 |
| --- | --- | --- | --- |
| 冰冻 | 格内不能有塔 | 经过该格的敌人移速减半；离开格子后仍保留减速，直至死亡 | 30 秒 |
| 毒气（待调整） | 无 | 以落点为中心 3×3，范围内敌我双方每秒失去 100 点生命，离开即停 | 10 秒 |

### 6.5 商店

| 项 | 规则 | 数值 |
| --- | --- | --- |
| 陈列 | 3 张塔牌 + 2 张技能牌 | 槽位数定稿 |
| 技能牌售价 | 一律 | 50 代币（暂定） |
| 塔牌售价 | 策划案未给 | 2026-12-03 重定价：A 3 / B 2 / C 5 代币 |
| 两档升级 | 全局增益，第二档更贵更划算 | 塔体强化（攻击/生命/攻速）：一档 3 代币 +10%，二档 7 代币 +30% |
| 重置商店 | 付费 | 首次 1，每次 +1，每关 ≤3 次，进新关重置 |
| 出售卡牌 | 返还 | 基础价 50%（技能牌和塔牌都可以卖；塔牌卖掉不影响已解锁塔型） |
| 涨价 | 第二大关起 | 2026-12-03 手稿：不涨价（step=0，恒 1.0） |

**塔牌槽的特殊规则（2026-12-03 改为纯随机）**：3 个塔牌槽从全部塔牌里随机抽，**不按「已解锁」过滤**。
`tower_duplicates=true` 时同一张塔牌可以同时占多个槽位；`false` 时按不重复抽（当前只有 A/B/C 三种，不重复就等于每样一张）。
已拥有的塔牌仍会再次出现：重复买到的牌不会重复解锁（已解锁），但会多一次免费建造。同一家商店里售出的槽位不能重复买，重置/下一家会重新抽。

## 6.6 已实现（2026-12-02，分支 `feat/p2-economy`）

| 文件 | 内容 | 验证 |
| --- | --- | --- |
| `scripts/core/json_config.gd` | `data/` 下 JSON 的统一读取器（带缓存与类型转换） | 通过 |
| `scripts/core/game_state.gd` | 14 个字段 + 写入方法，写后广播 | 通过 |
| `scripts/core/signal_bus.gd` | 27 条信号，冻结 v1 | 通过 |
| `scripts/economy/fee_system.gd` | 扣费、击杀奖励、拆塔退款、基地定时产费、产能升级加成 | 通过 |
| `scripts/economy/settlement.gd` | 开一局、进入本关、基地掉点、代币结算、推进关卡、重复结算防护 | 通过 |
| `scripts/economy/shop.gd` | 陈列、买卖、重置、两档升级、涨价；另给 P3 的 `get_panel_state()` 一次性面板数据 | 通过 |
| `scripts/cards/card_db.gd` | 牌库、起始牌组、技能牌合法性预检与请求；另给 P3 的 `get_start_deck_options()` / `get_hand_view()` / `get_card_view()` | 通过 |
| `scripts/cards/skill_effects.gd` | 六张技能牌的数值算法：`apply_tower_skill()`（A 100→130、C 特殊 350→455、间隔减半、范围 3 格宽 / 4×4）、`repair_plan()`（28 跳 700 点）、`slow_multiplier()`、`poison_profile()`、`area_offsets()`、`combine_multiplier()`（同类取更强不叠乘） | 通过 |
| `data/economy.json`、`data/cards/cards.json`、`data/shop/shop.json`、`data/start_decks/index.json` | 数值 v2：结算 60+2.0/点、产费 15/4s 上限 20 次、退款 50% 且不超原扣费、资源硬上限、涨价封顶 1.75 | 通过 |
| `scripts/economy/economy_config.gd` | 启动时的配置校验层（必填字段、类型、比例范围、档位递增、卡牌/塔型/牌组交叉引用、三关波次文件），并注入费用/代币上限 | 通过，0 错误 0 警告 |
| `scripts/economy/build_economy_bridge.gd` | P1 `BuildSystem.debit/refund` 的适配器：扣费、退款幂等、退款不超过累计扣费、未知塔型拒绝 | 通过（7 条断言） |
| `scripts/economy/combat_facts_bridge.gd` | P1 `CombatEvents.forward_fact` 的适配器：击杀按敌人类型查奖励、塔/基地/波次/胜负转正式信号 | 通过（7 条断言） |
| `scripts/economy/kill_reward.gd` | 击杀奖励按敌人面板自动计算（血量/威胁系数可配，支持手填覆盖） | 通过（6 条断言） |
| `docs/economy-model.md` | 经济模型：公式、参数来源、防膨胀机制、五关模拟、问题清单 | 文档 |

回归方式：工程里有 38 组冒烟断言（原 26 组 + 配置校验、数值集中、击杀去重、资源上下限、D6 开关与重置上限、第二关涨价、适配器幂等/上限、按强度奖励、事实桥），在 `feat/p2-economy` 分支上跑
`godot --headless --path . res://.tmp/smoke.tscn` 全绿；经济模拟跑 `res://.tmp/econ_sim.tscn`。两个测试脚本都不入库。

## 7. 经济数值定稿（2026-12-02，P2）

经济域的取值由 P2 按 `docs/economy-model.md` 拍板，已写入 `data/`，不再标「待拍板」。
此后调数值只改 `data/` 并在群里说一句，不改代码结构。

| 项 | 影响 | 定稿值 | 状态 |
| --- | --- | --- | --- |
| 拆塔返还比例 | `fee/sell_refund_ratio` | 50%（另有不超原扣费的上限） | 已定稿 |
| 击杀奖励 | `economy.json > kill_reward` 公式 + `data/enemies` 面板 | 自动算：当前 A 50 / B 45 / C 65（血量 × 威胁系数） | 已定稿（2026-12-03 策划口径） |
| 拆塔手续费 | `fee/sell_refund_fee` | 0 | 已定稿 |
| 每小关初始费用 | `fee/initial_fee` | 100 | 已定稿 |
| 基地产费节奏与上限 | `fee/passive_income` | 15 / 4s，每关 ≤20 次 | 已定稿 |
| 代币结算公式 | `settlement` | 剩余基地点数 ×1（每基地 3 点，1 点 = 1 代币） | 已定稿（2026-12-03） |
| 各关基地点数与基地数量 | `stations` | P1 三关均为 3 个基地、每基地 3 点，本关合计 9；三关都是 9 | 已定稿（2026-12-05 与 P1 交接对齐） |
| 塔牌售价 | `cards.json` | A3 / B2 / C5 代币 | 已定稿（2026-12-03 重定价） |
| 塔牌作用 | `Cards.consume_tower_card()` / `BuildEconomyBridge.debit_with_card()` | 解锁对应塔型 + 一次免费建造；消耗牌不扣费用、解锁保留；A 基础塔恒解锁 | 已定稿（2026-12-03 方案 C） |
| 两档升级的具体增益与价格 | `shop.json > upgrades` | 塔攻击/生命/攻速 +10% / +30%，3 / 7 代币 | 已定稿（2026-12-03 手稿） |
| 重置商店价格与次数 | `shop.json > reroll` | 1 起、每次 +1、每关 ≤3 次 | 已定稿 |
| 第二关起涨价曲线 | `shop.json > price_inflation` | 不涨价（step=0） | 已定稿（2026-12-03 手稿） |
| 起始牌组卡表 | `data/start_decks/index.json` | 三选一，每套 3 张：塔组 A/B/C、技能组 3 技能、混合组 A+C+修理；A 基础恒解锁，B/C 由牌组或商店塔牌解锁 | 已定稿（2026-12-03 方案 C） |
| 每关击杀数与时长（模拟用） | `stations.planning_*` | 24/27/33，75/90/100 秒 | 击杀数已按 P1 three_level_wave_contract 复核 |
| 挑战内容 | `Shop.get_challenge_info()` | 免费查看下一关敌人构成（按 station_index+1 选 index/index_level2/index_level3） | 已定稿（2026-12-05） |
| D6 降级开关 | `shop.json > features` | 挑战、重置都可关 | 已就绪 |
| 加攻击范围的持续时间与 4×4 方阵偏移 | `cards.json` | 25 秒，居中 | 仍待主策划（战斗口径） |
| 毒气是否敌我同伤、是否保留 | `cards.json` | 按策划案：同伤、保留 | 仍待主策划（战斗口径） |
| 隐身敌人面对多塔的选择顺序 | P1 的索敌 | 不归我 | 不归我 |

**规则**：改动已定稿项必须同步 `docs/economy-model.md` 第 10 节的决策记录。
完整推导、模拟曲线与假设理由见 `docs/economy-model.md`。

## 8. 里程碑（对齐分工方案的 D4 / D5 / D8 硬卡点）

| 里程碑 | 日期 | P2 交付 | 验收 | 状态 |
| --- | --- | --- | --- | --- |
| D1 | 11-28 | 契约冻结：`GameState` 14 字段、`SignalBus` 27 条信号、本文件、`data/` 四份配置、六个脚本 | 冒烟 24 组全绿；P1、P3 能按表编程 | **已完成**，待 PR 合入 `main` |
| D2 | 11-29 | `fee_system` 接上 P1 的真实建造 / 拆塔链路，复核占位数值 | 建塔扣费、余额不足被拒、拆塔退回 50% | 代码就绪，等 P1 调用 |
| D3 | 11-30 | 商店业务逻辑接上 P3 的商店场景 | 塔牌 / 技能牌能买，代币正确扣减 | 代码就绪，等 P3 场景 |
| D4 | 12-01 | 与全队对齐「能打一关」 | 选牌组进关卡、建塔、击杀得费、基地掉点、波次推进、胜利结算，全程无报错 | 待联调 |
| D5 | 12-02 | 「胜利 → 商店 → 再胜」闭环。**验收时用技能组或跳开局**，塔组开局塔牌槽是空的 | 完整循环跑通 | 待联调 |
| D6 | 12-03 | 六张技能牌效果与 P1 对接 | 四张塔技能 + 两张地块技能生效 | 待 P1 |
| D7 | 12-04 | 三套起始牌组定稿、数值调整 | 三套牌组各能开局 | 待调 |
| D8 | 12-05 | 功能冻结前修缺陷，配合 P3 出包 | 连续三关不崩 | 待 |

## 9. 给 P3 的答复（对《P3 任务全景流程图》第三节的 5 条）

| # | P3 的需求 | 状态 | 你该怎么做 |
| --- | --- | --- | --- |
| 1 | `data/start_decks/` 的字段结构、跳过时默认给哪一套 | **已完成** | 别直接读 JSON，用 `Cards.get_start_deck_options()`。返回数组，每项 `{id, name, desc, cards, card_names, is_skip}`，**最后一项固定是「跳过」**。跳过的口径：只解锁 A 塔、不带任何牌（策划案原话「跳过时只给 1 种基础炮台」） |
| 2 | `deck_id` 的装配入口函数（`Flow.start_run` 里现在留的是 TODO） | **已完成** | 调 `Settlement.start_run(deck_id)`。它一次做完：清零状态 → 装配牌组 → 解锁塔型 → 发 `run_started`。跳过传 `&""`。<br>⚠️ 把 `Flow.start_run()` 里原来的 `GameState.reset_run()` **删掉**，否则会把刚装好的牌组再清空一次 |
| 3 | `last_station_reward`（结算面板要显示本关赚了多少代币，信号里没有） | **本次新增** | 读 `GameState.last_station_reward`（失败为 0）。也可以监听 `station_settled(station_index, tokens_gained)`，两者同值 |
| 4 | `station_index` 由谁 +1 | **归 P2，P3 不要碰** | `Settlement` 监听 `shop_closed` 后自动 +1；也可显式调 `Settlement.advance_to_next_station()`（返回 `false` 表示已经是最后一关）。下一关的状态由战斗场景 `_ready` 调 `Settlement.begin_current_station()` 就位 |
| 5 | 商店逻辑与外观的切分点：`shop.gd` 有哪些公开函数 | **已完成** | 见下方 9.1 |

### 9.1 商店：P3 可调用的全部公开函数

```gdscript
# 开关（商店场景 _ready 调一次 open，关闭按钮调 close）
Shop.open_shop(GameState.station_index)
Shop.close_shop()

# 一次拿全部面板数据（推荐：只调这一个）
var state := Shop.get_panel_state()
#   state.offers      陈列，每项 {kind, card_id, name, desc, price, sold, affordable, card}
#   state.upgrades    两档升级，每项 {id, name, current_tier, max_tier, next_tier, next_price, next_desc, maxed, affordable}
#   state.sellable    可卖的技能牌，每项 {card_id, name, refund, card}
#   state.reroll_cost / state.can_reroll
#   state.tokens / state.station_index / state.challenge

# 也可以分开取
Shop.get_offers()  Shop.get_offer_view_models()  Shop.get_upgrade_view_models()
Shop.get_sellable_cards()  Shop.get_reroll_cost()  Shop.get_price(card_id)

# 动作（全部返回 bool，失败会发 purchase_failed 说明原因）
Shop.buy_tower_card(card_id)   Shop.buy_skill_card(card_id)
Shop.buy_upgrade(upgrade_id)   Shop.reroll()   Shop.sell_card(card_id)
```

**边界**：价格、是否售罄、是否买得起、是否满级，全部由 `get_panel_state()` 的 `price / sold / affordable / maxed` 给出，**P3 不要自己算**（涨价系数在 P2 的数据里，界面算一定算错）。

### 9.2 HUD 塔牌栏

- 手牌数据：`Cards.get_hand_view()`，每项含 `id / name / kind / desc / price / target / requires_attack_min / owned`。
- 「哪张牌此刻可打出」**不需要 HUD 预判**：牌一直留在手里，玩家拖到非法目标时，P2 或 P1 会发 `skill_request_rejected`，P2 自动把牌退回并广播 `deck_changed`。
- HUD 想给提示，就按 `target`（`tower` / `cell`）和 `requires_attack_min`（例如加攻击力要求攻击力 ≥ 1，对 B 阻挡塔无效）显示一行小字即可。

### 9.3 结算面板读什么

```gdscript
GameState.last_station_reward   # 本关获得代币
GameState.base_points           # 剩余基地点数
GameState.base_total_points     # 本关初始基地点数（画比例用）
GameState.enemies_killed        # 本关击杀
GameState.towers_built          # 本关建塔
GameState.tokens                # 当前总代币
```

## 10. 每次提交前的自查四问
1. 写状态后有没有**立刻发信号**？
2. 有没有把数值**写死在代码里**（应该在 `data/`）？
3. 有没有**跨轨**（用代币补费用、用费用买牌）？
4. 有没有**改已冻结的信号名或字段名**？












