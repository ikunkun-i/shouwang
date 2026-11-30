# assets/audio —— 音频资源目录

本目录由 **P3（坤坤）** 维护，需求清单见 [`docs/音效需求清单.md`](../../docs/音效需求清单.md)。

```
assets/audio/
├── bgm/     # 背景音乐，OGG Vorbis，无缝循环
└── sfx/     # 音效，WAV 16bit 44.1kHz 单声道
```

## 交付约定（音频同学只需记这三条）

1. **文件名 = 需求清单里的 ID，全部小写**：
   - `sfx/sfx_ui_01.wav`、`sfx/sfx_cbt_08_v2.wav`
   - `bgm/bgm_03.ogg`
   不要在文件名里加"点击""击杀"这类语义词，对不上号时很难查。
2. **同一 ID 的变体加 `_v2` / `_v3`**，最多 3 个。变体是同一事件的备选，不是新需求。
3. **BGM 必须是可无缝循环的文件**，loop 点（秒）写进交付清单；SFX 不要留 0.1 秒以上的静音尾巴。

## 格式与体积

| 类型 | 格式 | 单条上限 |
|---|---|---|
| BGM | OGG Vorbis | 2.5 MB |
| SFX（≤2s） | WAV 16bit 44.1kHz 单声道 | 200 KB |
| SFX（>2s，胜利/失败动机等） | OGG Vorbis | 500 KB |

全部音频合计 ≤ 15 MB。`.wav / .ogg / .mp3` 已配在 `.gitattributes` 走 Git LFS，直接 `git add` 即可。

## 交付时请一并给

- `交付清单.txt`：文件名 / 时长 / 循环点 / 来源 / 许可（CC0、CC-BY、自制）
- 来源与许可要能写进 `docs/AI使用与素材声明.md`，赛事要求全部素材可开放许可

## 程序侧怎么用（音频同学不用管这段）

- 播放接口：`Audio.play_sfx(stream, volume_db)`、`Audio.play_bgm(stream, volume_db)`（`scripts/core/audio.gd`）
- 事件接线：由 `scripts/ui/audio_hooks.gd` 按 ID → 路径查表，文件缺失时静默跳过并打一条 `push_warning`，不会阻塞游戏
- 总线：`BGM` / `SFX` 运行时自动创建，音量由设置界面调

## 缺件自检

按 `docs/音效需求清单.md` 的 ID 列表逐个核对 `sfx/` 下是否有对应文件；P0 应到 39 条 SFX + 4 条 BGM，缺任何一条都视为 P0 未完成。
