---
description: 查看/设置 Qwen 公主皮肤（背景、图层、开关） · Show/configure the Qwen princess skin
---

调用 qoder-maid-atelier MCP 服务器的 `maid_skin_config` 工具读取当前皮肤设置并向用户汇报（背景组合 bg、壁纸透明度 bgOpacity、图层 only、叠加层运行状态）。用户想换背景、隐藏/恢复某些皮肤层或恢复默认时，调用 `maid_skin_config` 传入对应参数；需要启动/停止/重启叠加层时调用 `maid_skin_control`（action: start / stop / restart / status）。若该 MCP 服务器不可用，直接说明服务器未连接。

Call `maid_skin_config` / `maid_skin_control` of the `maid-atelier` MCP server to read or change the Qwen princess skin settings. If the MCP server is unavailable, say the server is not connected.
