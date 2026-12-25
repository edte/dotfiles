# Rime 配置规则

- 当前主力方案是**魔然自然码 fixed 版本（`moran_fixed`）**，已经不是原版魔然。
- 修改词频、重码顺序或增删词条时，**不要维护自定义词库（`moran_custom_phrases.txt`），直接修改 `moran_fixed_simp.dict.yaml`**。
- `moran_fixed` 实际加载的字典是 `moran_fixed_simp.dict.yaml`（不是 `moran_fixed.dict.yaml`），其 `sort: original`，候选顺序以词典中的行顺序为准。
- 修改词库或 Lua/配置后，执行 `"/Library/Input Methods/Squirrel.app/Contents/MacOS/Squirrel" --reload` 重新部署生效。

# 打字统计与同步（背景索引）

- 采集：`lua/typing_stats.lua`（挂在 `moran_fixed.custom.yaml`，只读旁路不影响输入；西文态不记录明文）。
- 数据：`~/code/input-analyze/data/YYYY-MM-DD.jsonl`（私有独立仓库）。
- 分析：`tools/typing_stats_report.py`（支持 `--days N`、`--date YYYY-MM-DD`）。
- 同步：`~/code/input-analyze/sync.sh` 自动提交并推送 `data/`；定时任务为 `launchd/com.edte.input-analyze-sync.plist`（每 30 分钟一次，可通过 `make sync-input-analyze` 手动同步、`make install-input-analyze-timer` / `uninstall-input-analyze-timer` 启停）。
- 排查打字问题、优化词库/简码或统计逻辑时，直接现查上述脚本和最新日志数据，不依赖文档里的静态结论。
