# Qwen 公主皮肤 · qoder-maid-atelier

![Qwen 公主 · 四套换装立绘](docs/keyvisual-16x9.jpg)

给 Qoder CN 主窗口套一层透明的 Qwen 公主主题皮肤：细金线边框、顶部横幅、左侧圆窗头像与竖排字、右下角可换装的公主立绘，以及可选的蓝紫背景。纯本地 WPF 叠加窗，鼠标穿透，不修改 Qoder 任何文件，不联网。

## 皮肤内容

- **边框** `frame`：窗口内侧 7.5px 的细金线（渐变淡金）。
- **横幅** `banner`：顶部居中「Qwen 公主 · QWEN PRINCESS」+ 扇贝花边。
- **圆窗** `rail`：左侧图标栏空白处的圆窗头像（公主面部）+ 竖排「QWEN公主」丝带。
- **立绘** `maids`：右下角 Qwen 公主全身立绘，左上角一枚圆形「换」按钮，点击循环切换 4 套服装：
  汉服（原版）→ 洛丽塔洋装 → 和风浴衣 → 女仆装 → 汉服。
  按钮不抢前台焦点（点击不闪烁），立绘与按钮只在 Qoder 为前台窗口时出现。
- **背景** `bg`（整窗覆盖，点击穿透，叠在 Qoder 内容之上）：
  | 键 | 效果 |
  | --- | --- |
  | `tint` | 全窗蓝紫粉薄雾渐变 |
  | `pattern` | 星纹平铺底纹 |
  | `silk` | 四角星芒金饰 |
  | `paper` | 全幅壁纸（云海、星点、月亮），透明度由 `bgOpacity` 控制 |
  | `none` / `all` | 全关 / 全开；也可逗号组合，如 `tint,silk` |

默认：`bg = "tint,silk"`、`bgOpacity = 0.32`、`only = "frame,banner,rail,maids"`。

## 行为说明

- 仅当 Qoder 是前台窗口且未最小化时显示；切到其他软件自动隐藏，切回自动恢复。
- 叠加层挂在 Qoder 窗口的 owner 链下，不设 TOPMOST；并会持续清理 Qoder 主窗口上残留的置顶状态（包括旧版叠加层或客户端自身把主窗口顶到最前导致「点其他应用又跳回 Qoder」的问题）。
- 皮肤运行期间 Qoder 自身菜单里的「窗口置顶」会失效（语义冲突）。
- 全程鼠标穿透：只有「换」按钮所在的小圆区域接收点击，其余点击全部落回 Qoder。

## 入口与配置

- 插件服务 `server/index.mjs`（MCP，stdio）：随插件加载自动启动，拉起 `overlay/maid-overlay.ps1` 叠加层；服务退出时自动停止叠加层。
- MCP 工具：
  - `maid_skin_config`：读取/修改设置（`bg`、`bgOpacity`、`only`、`reset`），修改后叠加层重启生效。
  - `maid_skin_control`：`action` = `start` / `stop` / `restart` / `status`。
- 命令 `/maid-atelier`、技能 `qwen-skin`：对话里直接说“换背景 / 关掉横幅 / 只留立绘 / 恢复默认皮肤”即可。
- 设置文件：`~/.qoder-cn/maid-atelier.json`（环境变量 `QODER_MAID_CONFIG` 可覆盖路径）。
- 叠加层日志：`%TEMP%\qoder-maid-atelier-overlay.log`；pid 文件 `%TEMP%\qoder-maid-atelier-overlay.pid`。

## 目录结构

```
.mcp.json                     MCP 服务声明（maid-atelier）
.qoder-plugin/plugin.json     插件清单
commands/maid-atelier.md      /maid-atelier 命令
skills/qwen-skin/SKILL.md     技能说明
server/index.mjs              本地 stdio MCP 服务 + 叠加层生命周期
overlay/maid-overlay.ps1      WPF 叠加层（PowerShell 5.1）
overlay/maid-overlay.xaml     皮肤界面 XAML
overlay/assets/               立绘与背景素材（4 套服装 + 壁纸 + 星纹图块）
docs/keyvisual-16x9.jpg       16:9 展示图（四套换装立绘）
```

## 环境要求

- Qoder CN Desktop（Windows 10/11）。
- 叠加层使用 Windows PowerShell 5.1（无需额外安装）；`overlay/maid-overlay.ps1` 为纯 ASCII，无需 BOM。
- MCP 服务运行在 Qoder 自带 Node 运行时上。

## 隐私与卸载

全程本地：只读本机屏幕状态（窗口位置/前台窗口），不联网、不上传；只写本机设置文件与临时目录日志。卸载 = 移除本插件（并在需要时结束残留的 `maid-overlay.ps1` 进程）。

## 版本

- 0.1.0：首个版本。Qwen 公主立绘四套换装 + 「换」按钮（无焦点闪烁）、圆窗头像、横幅、细金线边框、`-Bg` 背景层（tint/pattern/silk/paper）与置顶清理。
