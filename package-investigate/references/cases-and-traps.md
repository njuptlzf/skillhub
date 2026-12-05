# Cases and traps — load when a symptom looks familiar

触发：报错或配置形态与下面案例/陷阱相似。案例是经验，不是当前事实；仍须用文件链和渲染结果验证。

## 实战范式

### automq SASL

报错 `ILLEGAL_SASL_STATE` → 定位 automq → `find-kapp-values` 得 default.yaml + chart/values.yaml → 渲染链分析发现 console config.yaml 是 values 透传、console 读 `sasl.enabled` → 根因：listener PLAINTEXT 与 console SASL 配置矛盾 → 修复落 default.yaml（而非测试文件）+ 表单化走 `/build-jsonform` 加 protocol 字段 + 远程环境只读核证业务约束（obs-otel-collector 无 SASL 凭据 → 保持 PLAINTEXT）。

### kworkGwInit 迁移残留（跨命名空间）

报错 `services.kworkGwInit.service 未定义` → 定位目标 package → `find-kapp-values` 得 default.yaml + chart/values.yaml → 确认 `kworkGwInit` 已迁移到 `jobs` → OCI chart 拉取验证通过 → 用户实际下发 values 仍含 `services.kworkGwInit` → 进入结构迁移残留分支 → `/cbm-investigate` 分析 kapp 合并逻辑 → 根因：`GetLatestComponentConfig` 读取的 `deploy_tasks_components` / `env_components` 历史 `ValuesYaml` 仍保留旧 key，`MergeYamlsWithMultilineAndEmpty` 不删除历史 key → 修复：chart 模板兼容兜底，或人工清理历史配置，或 kapp 合并逻辑按模板裁剪。

## 已知陷阱

| 陷阱 | 规避 |
|------|------|
| 只修用户给的临时 values 文件 | Phase 1 先定位 kapp 同级 values，修复落源头文件 |
| 想当然认为 values 文件叫 default.yaml | 用 `find-kapp-values.sh` 按 `modes[].values` 定位 |
| kapp values 加了 key 不同步 chart/values.yaml | 业务门控 2 |
| 不问 jsonform 联动直接改 kapp values | 业务门控 1，先咨询 |
| 远程环境直接改配置 | 只读检查，修复只落本地 package 文件 |
| bump 后只同步 spec/Chart 一对就发布 | 门禁还查 metadata==appVersion 一对；bump 后必跑 `/validate-package-version` |
| values-only 改动 bump spec.version | 渲染层豁免，交付轴是 OCI metadata.version；OCI 方向问用户 |
| package 层三层都正确仍报错，没有主动跨到 kapp 仓库 | Phase 2 结构迁移残留分支强制委托 `/cbm-investigate` |
| 发现旧 key 就归咎于 chart 版本滞后 | 必须拉取 OCI chart 验证，排除后才进入结构迁移残留分支 |
