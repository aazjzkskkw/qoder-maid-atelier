---
name: qwen-skin
description: 显示和设置 Qoder 主窗口的 Qwen 公主皮肤：细金线边框、顶部横幅、左侧圆窗头像与竖排「QWEN公主」、右下角 Qwen 公主立绘（汉服 / 洛丽塔 / 浴衣 / 女仆四套服装，点「换」按钮循环切换），以及可选的蓝紫薄纱 / 星纹 / 四角星芒 / 全幅壁纸背景；可改背景、透明度、开关各皮肤层或启停皮肤。当用户提到皮肤、换装、立绘、背景、边框、Qwen 公主、桌面宠物，或要求开关/调整这些视觉元素时使用。全程本地叠加显示，鼠标穿透，不修改 Qoder 文件，不联网。 / Configure the Qwen princess overlay skin for the Qoder main window: gold hairline frame, top banner, side medallion + vertical lettering, an outfit-cycling standee (hanfu / lolita / yukata / maid) and an optional lavender backdrop (tint, star pattern, corner sparkles, wallpaper). Local overlay only, click-through, no network.
---

# Qwen 公主皮肤

在 Qoder CN 主窗口上叠加一层透明皮肤（仅当 Qoder 是前台窗口时显示，全程鼠标穿透，不修改客户端文件）。

- **frame**：7.5px 内缩的细金线边框
- **banner**：顶部居中横幅「Qwen 公主 · QWEN PRINCESS」
- **rail**：左侧图标栏的圆窗头像（Qwen 公主）+ 竖排「QWEN公主」丝带
- **maids**：右下角 Qwen 公主立绘 + 左上角「换」按钮，点击循环切换 4 套服装（汉服 → 洛丽塔 → 浴衣 → 女仆）
- **bg 背景**（叠在 Qoder 内容之上、皮肤之下，整窗覆盖，透明度可调）：
  - `tint`：全窗蓝紫粉薄雾渐变
  - `pattern`：星纹平铺底纹
  - `silk`：四角星芒金饰
  - `paper`：全幅壁纸（云海、星点、月亮；`bgOpacity` 约 0.32 清淡，0.55 左右为可读上限）

默认：`bg = "tint,silk"`，`bgOpacity = 0.32`，`only = "frame,banner,rail,maids"`。

## 设置（MCP 工具 `maid_skin_config`，服务器 `maid-atelier`）

用户说“换成星空背景 / 关掉星纹 / 加壁纸 / 隐藏横幅 / 只留立绘 / 恢复默认皮肤”等时调用：

- `bg`：`tint` `pattern` `silk` `paper` 的逗号组合，或 `none` / `all`（如 `tint,silk`）
- `bgOpacity`：壁纸透明度 0~1
- `only`：`frame` `banner` `rail` `maids` 的逗号组合，或 `none` / `all`
- `reset: true`：恢复默认

不传修改参数只调用一次可读取当前设置。修改后叠加层自动重启并立即生效；设置保存在 `~/.qoder-cn/maid-atelier.json`（可用环境变量 `QODER_MAID_CONFIG` 覆盖）。

## 启停（MCP 工具 `maid_skin_control`）

`action`：`start` / `stop` / `restart` / `status`。插件服务启动时会自动拉起叠加层，服务退出时自动停止。

## 汇报口径

- 告诉用户当前设置项与叠加层是否在运行（`maid_skin_config` 返回的 `config`、`overlay.running`、`overlay.pid`）。
- 皮肤仅在 Qoder 为前台窗口时可见；切换其他软件会自动隐藏，这是设计行为，不是故障。
- 覆盖上限只在透明度：整窗可 100% 覆盖，但壁纸超过约 0.55 后可读性明显下降。
