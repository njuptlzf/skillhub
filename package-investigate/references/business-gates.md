# Business gates — load before any fix

触发：准备改 kapp values、jsonform、chart 模板、版本号，或进入修复后验证。不要在定位阶段加载本文件。

## 修复前门控（逐项确认）

1. **kapp values 加 key → jsonform 联动咨询**：kapp values 与 jsonform 联动，新增 key 时咨询用户是否 jsonform 化（目的：用户可在表单操作）：
   - application 级（多组件共用的连接配置）还是 component 级（组件私有）？agent 给出建议并咨询用户；
   - jsonform 化后走 `/build-jsonform`（其步骤 0 归属门控 / 0.5 联动反查 / 0.6 存量兼容咨询已内置）。
2. **kapp values 新增 key → chart/values.yaml 同步默认值**：两层必须同时有，否则非表单部署路径取空值。
3. **存量兼容性**：改模板前确认 package 是否已上线（未上线则裸引用，禁止擅自加 default 兜底）。
4. **多行模板禁令**：kapp values 模板分支必须单行（DEVELOP-92，详见 build-jsonform）。
5. **结构迁移后的历史数据清理**：当组件配置发生跨命名空间迁移（如从 `services` 迁移到 `jobs`），确认 kapp 平台是否保留旧历史 values。若保留，修复方案必须包含以下之一：
   - chart 模板兼容兜底（跳过/容忍旧 key）；
   - 人工清理步骤（含具体操作命令/SQL）；
   - kapp 合并逻辑增加按当前模板裁剪旧字段。

## 版本号硬规则

发布门禁 `build/build-push.sh` check() 同款，历史遗留不一致也会被拦：

- kapp.yaml `spec.version` == chart/Chart.yaml `version`（chart tag）；
- kapp.yaml `metadata.version` == chart/Chart.yaml `appVersion`（OCI kapp manifest tag）。

任何 bump 后必跑 `/validate-package-version`，不以 chart/ 是否变更为条件。

**渲染层豁免**：仅改 kapp 同级 values/jsonform → 不需 bump spec.version（values 随 OCI manifest 以 metadata.version tag 分发，交付轴是 OCI 版本而非 chart 版本）；OCI 版本对齐/升级方向必须问用户（详见 validate-package-version 规则 2/3）。

## 修复后场景矩阵（必走门禁）

每次修复/重构后，除渲染前后 diff 外，必须走 `/validate-package-template` 完整模式跑场景矩阵——按本次 diff 涉及的条件分支（`{{- if }}`）与优先级/兜底链枚举组合，不止验证改动点：

- 每个 if/else 分支：真值 + 假值各 1 场景；
- 每条优先级链（如 A 优先于 B，C 兜底）：依次测“仅 A 生效 / A 缺省 B 生效 / AB 皆缺省 C 兜底”；
- 边界：空值（`--set key=`）/ 类型切换 / 数组残缺 / 多源字段（URL 派生 vs 显式配置）冲突组合。

禁止只做改动点定向验证——对优先级链/分支重构有结构性盲区（兜底分支的回归测不出）；行为变更类修复必须场景矩阵全绿后才可提交。断言用结构化解析（python yaml）而非宽 grep。
