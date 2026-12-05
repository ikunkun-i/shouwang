# Boss 关（I-1-4，station_index=3）数据模板

> 背景：L4 已砍，保留 L5「海盗头子」。当前 `economy.json` 是 3 关；Boss 关作为**第 4 关（station_index = 3）**接进去。
> 下面每一项填好后，P2 只需要改 `data/` 和 `total_stations`，代码已经预留：挑战面板会读 `index_level4.json`，波次校验按 stations 数量自动扩。
> 填完把本文件删掉或改成正式说明即可。

## 1. 关卡

| 项 | 填什么 | 示例 |
| --- | --- | --- |
| station_index | 固定 3 | 3 |
| 关卡名 | P1 的场景标签 | I-1-5 |
| 地图场景 | `res://scenes/battle/...` | 由 P1 提供 |
| 基地数量 | Boss 关有几个基地 | 3 或 1 |
| 每基地点数 | 默认 3；要特例请写 | 3 |
| 失败条件 | 全部基地失守才失败 | 与前三关一致 |

## 2. 波次（P1 填真实数据）

每波一组：

```json
{
  "level": 5,
  "station_index": 3,
  "wave_index": 1,
  "delay_after_wave": 4.0,
  "spawns": [
    {"enemy_id": "A", "count": 2, "interval": 3.0, "start_delay": 0.0,
     "path_id": "path_1", "route_variant": ""}
  ]
}
```

需要告诉 P2：

- 一共几波；
- 每波有哪些敌人、数量、间隔、开始延迟、走哪条 path、哪个分支；
- Boss 在第几波出现、是否单独一波；
- 波与波之间的等待时间（默认 4 秒）。

P2 收到后放到 `data/waves/level5_wave_XX.json`，并把 `index_level4.json` 的 `waves` 与 `total_waves` 填上。

## 3. Boss 本体（`data/enemies/enemies.json` 加一条）

```json
{
  "id": "BOSS",
  "name": "海盗头子",
  "attack": 100,
  "hp": 5000,
  "attack_interval": 1.5,
  "attack_radius": 1,
  "move_speed": 0.5,
  "reward_fee": 0,
  "can_be_targeted": true,
  "can_be_blocked": false,
  "facing_block_immune": true,
  "special": {"type": "boss", "_note": "撞到基地直接摧毁"}
}
```

- 奖励不用填（`reward_fee` 保持 0）：P2 的 `KillReward` 会按公式从血量/威胁算出，**上限 200**；如果希望 Boss 固定给某个值，改成 `auto_with_override` 并填 `reward_fee`。
- 如果 Boss 有独立技能（召唤、冲锋等），写在 `special` 里，P1 实现、P2 只读需要的经济字段。

## 4. 基地与信号

- 普通漏怪：`base_lost(base_id)`，每漏一个扣 1 点（P1 的 `configure_points` 模式）。
- Boss 撞基地：`base_destroyed(base_id, points_lost)`，`points_lost` 传该基地**剩余点数**；P2 已实现结算。
- P2 已在分支把 `base_lost_deduction` 改成 1；等 P3 的 feat/p3-levels（含 `configure_points`）先合 main 后再合 P2。

## 5. 经济确认（P2 自己填）

| 项 | 当前 3 关 | Boss 关接进来后 |
| --- | --- | --- |
| total_stations | 3 | 4 |
| 每关点数 | 9 | 9（若 3 基地）或 3（若 1 基地） |
| 代币总产出 | 27 | 36（3 基地）或 30（1 基地） |
| 商店 | 价格 1–7 | 先不动；实机看购买次数再调 |

## 6. 验收

- 第 4 关能加载 Boss 地图与波次，HUD 显示「共 X 波」；
- Boss 撞基地后该基地消失，总点数扣剩余点数；
- 清完波次/击败 Boss 后结算，代币 = 本关剩余点数；
- 通关后不再进入第 5 关（`total_stations = 4`）。



