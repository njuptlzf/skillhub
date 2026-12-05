# Structural migration residue — load when three conditions match

触发：报错 key 不在当前 package 文件链中，但仍出现在用户实际下发的 values / HelmRelease `spec.values` 里。不要因为“看到旧 key”就进入本分支。

## 三条件（必须同时满足）

1. 报错 key 已不在当前 package 的 `kapp values` / `chart/values.yaml` / `templates` 中；
2. 用户实际下发的 values 或 HelmRelease `spec.values` 中仍包含该 key；
3. OCI chart 拉取验证通过，确认不是 chart 版本滞后。

## 强制动作

1. 用当前 package 文件链渲染出参考 values，与实际下发 values 做 key 级 diff。
2. 差异 key 归属判定：
   - 当前 package 模板中不存在 → 来源为 **kapp 历史配置合并**；
   - 当前 package 模板中存在但值不同 → 来源为 jsonform / 应用表单覆盖。
3. 委托 `/cbm-investigate`（thin resolver，不依赖已退休的 `/investigate`）分析：
   - `GetLatestComponentConfig` 历史配置读取路径（`internal/apps/shared/compconfig/merger/helper/history_config.go`）；
   - `MergePriorityFormValues` / `MergeYamlsWithMultilineAndEmpty` 合并优先级（`internal/apps/shared/compconfig/merger/base_spec.go`、`internal/utils/yamlutil/merge.go`）；
   - 该 key 在 jsonform schema 中的历史存在性（`packages/<pkg>/jsonform/*.schema.tmpl`）。

## 结论分支

- 历史 `ValuesYaml` 仍保留旧 key，且合并逻辑不会删除 → 三选一修复：chart 模板兼容兜底 / 人工清理历史配置 / kapp 合并逻辑按当前模板裁剪旧字段。
- 若差异 key 仍在模板中，只是值被覆盖 → 回到业务门控的 jsonform 联动路径，不要误判为历史残留。

委托 `/cbm-investigate` 时给出具体符号与文件路径；代码级分析走它的 F1 只读检查，必要时 F2 失败测试，再由你决定修复落点。
