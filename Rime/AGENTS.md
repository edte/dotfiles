# Rime 配置规则

- 当前配置已经不是原版魔然。修改词频、重码顺序或增删词条时，**不要维护自定义词库（`moran_custom_phrases.txt`），直接修改 `moran_fixed_simp.dict.yaml`**。
- `moran_fixed` 方案实际加载的字典是 `moran_fixed_simp.dict.yaml`（不是 `moran_fixed.dict.yaml`），其 `sort: original`，候选顺序以词典中的行顺序为准。
- 修改词库后，执行 `"/Library/Input Methods/Squirrel.app/Contents/MacOS/Squirrel" --reload` 重新部署生效。
