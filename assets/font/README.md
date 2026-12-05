# 字体

| 文件 | 字体 | 角色 | 许可 | 来源 |
| --- | --- | --- | --- | --- |
| `SarasaGothicSC-Regular.ttf` | 更纱黑体 Sarasa Gothic SC Regular | 界面正文 / 小字号说明、数值、提示 | SIL Open Font License 1.1（可随游戏分发、可商用、需保留许可与署名） | https://github.com/be5invis/Sarasa-Gothic |
| `GlowSansSC-Normal-Regular.otf` | 未来荧黑 Glow Sans SC Normal Regular | 标题 / 大字号展示（主菜单标题、关卡名、卡片名、按钮主文案） | SIL Open Font License 1.1 | https://github.com/welai/glow-sans |
| `NotoSansSC-Regular.otf` | Noto Sans SC Regular（暂留兜底） | 新字体验收无误后从仓库移除，当前不再被主题引用 | SIL Open Font License 1.1 | https://github.com/notofonts/noto-cjk |

## 分工口径

- **更纱黑体（正文款）**：主题 `default_font`，所有 Label 的描述、数值、提示小字默认继承。
- **未来荧黑（标题款）**：主题里 `Button/font` 已指向它（按钮主文案）；各场景大标题 Label 通过 `theme_override_font/font` 单独挂接。
- 若要调整某段文字用哪款：正文/小字改主题默认字体；标题/按钮文案在对应节点加 `theme_override_font/font` 覆盖。

## 为什么必须自带字体

Godot 4 的默认字体不含汉字，不显式指定字体时，界面上的中文会渲染成方块（豆腐块）。本项目在 `project.godot` 的 `[gui] theme/custom` 指向 `res://scenes/ui/theme/ui_theme.tres`，该 Theme 的 `default_font` 就是正文款字体，其余控件默认继承。

## 换字体时怎么改

1. 新字体放进本目录，用 Godot 编辑器打开一次（或 headless 跑两遍 `--import`）生成 `.import` 与 `.fontdata`。
2. 改 `scenes/ui/theme/ui_theme.tres` 的 `ext_resource` 路径；标题款在主题或节点上覆盖。
3. 正式发布前只保留实际用到的中文字体，避免包体无谓变大；临时兜底字体确认无误后删除。

## 授权与署名

- 更纱黑体 Sarasa Gothic：© be5invis 等，基于 Iosevka / Inter / 思源黑体合并，SIL Open Font License 1.1。
- 未来荧黑 Glow Sans：© 2021 Project Welai，基于思源黑体 / Fira Sans / Raleway 构建，字体 SIL Open Font License 1.1（构建代码 MIT）。
- Noto Sans SC：© Google / 思源黑体参与者，SIL Open Font License 1.1。
- OFL 1.1 允许在游戏内嵌与分发、可商用，但须保留原始许可信息与版权署名，不得单独把字体文件作为素材包转售。

## 提交《AI 使用与素材声明》时抄这段

> 字体：更纱黑体 Sarasa Gothic SC Regular 与未来荧黑 Glow Sans SC Normal Regular，均采用 SIL Open Font License 1.1，允许在游戏内嵌与分发，已保留原始许可信息与版权署名；来源分别为 be5invis/Sarasa-Gothic、welai/glow-sans。Noto Sans SC Regular 为临时兜底，验收后移除。
