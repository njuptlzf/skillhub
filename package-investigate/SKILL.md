---
name: package-investigate
description: "当排查、分析、修复 kapp package 问题的编排技能（Helm chart / kapp values / jsonform 三层联动）时使用。用户提供日志、报错、values 等上下文时，先定位生效配置文件链，分析根因后按业务规则门控，再按需委托 cbm-investigate / build-kapp-package / build-jsonform / validate-package-template + validate-package-version。"
metadata:
  category: pattern
  domain: devops
  role: engineer
  triggers:
    - "package 问题排查"
    - "chart 修复"
    - "values 不生效"
    - "渲染错误"
    - "配置未生效"
    - "package-investigate"
  tier: 1
---

# Package Investigate — thin router

> `<skill>` = 本技能安装目录。委托一律用技能名：`/cbm-investigate`、`/build-jsonform`、`/build-kapp-package`、`/validate-package-template`、`/validate-package-version`。

kapp package 排查修复的**编排层**：定位文件链 → 根因分析 → 按问题类型委托执行 skill。不亲自做模板/jsonform 改造。本文件是 resolver；详细规则按需加载。

## 文件链模型（先建立再排查）

```
<pkg>/kapp.yaml                # spec.modes[].values / jsonform / applicationJsonform / version
<pkg>/chart/values.yaml        # chart 默认值；kapp values 新增 key 须同步
<pkg>/chart/templates/         # Helm 渲染逻辑
<主组件pkg>/app-jsonform/       # 应用配置三件套
<pkg>/jsonform/                # 组件配置三件套（消费前物化）
```

先问两件事：用户给的 values 是临时测试文件还是 kapp 产物（临时文件只是症状载体，修复必须落源头文件）；报错 key 是否已不在当前文件链但仍在实际下发 values 里（若是，进入结构迁移残留分支）。

## 流程

- **Phase 1 定位**：`bash <skill>/scripts/find-kapp-values.sh <pkg> [mode]`；从报错推断 package，确认 kapp values、chart 默认值、关联 jsonform，对比用户 values 与文件链。
- **Phase 2 根因**：用户 values → kapp values → chart defaults 三层对比，`helm template` 复现并 diff。若满足结构迁移残留三条件，加载 `references/structural-migration.md` 并委托 `/cbm-investigate`。代码级问题（调用链/影响面）委托 `/cbm-investigate`（thin resolver，不依赖已退休的 `/investigate`）；运行时问题只读检查，KUBECONFIG 由用户提供，禁止改远程资源。
- **Phase 3 修复路由**：

| 问题类型 | 委托 skill |
|---|---|
| chart 模板改造 / K8s 清单转 package | `/build-kapp-package` |
| jsonform 改造（新增字段/表单化/重构三件套） | `/build-jsonform` |
| 模板渲染验证 | `/validate-package-template` |
| 版本号改动 / 发布前 | `/validate-package-version` |
| 结构迁移后的历史配置清理 | `/cbm-investigate` 定位函数后，决定 chart 兜底或 kapp 合并逻辑修复 |

版本号两对一致性：`spec.version == chart/Chart.yaml version`，`metadata.version == chart/Chart.yaml appVersion`。任何 bump 后跑 `/validate-package-version`；仅改 values/jsonform 属渲染层豁免，但 OCI 升级方向必须问用户。

## Deep-load routing — 仅在触发时加载

| Trigger | Load |
|---|---|
| 修复前任何 kapp values / jsonform / chart / 版本号改动 | `references/business-gates.md`（5 条业务门控 + 版本规则 + 场景矩阵门禁） |
| 结构迁移残留三条件满足 | `references/structural-migration.md`（跨仓合并逻辑分析与强制动作） |
| 遇到似曾相识的报错或陷阱 | `references/cases-and-traps.md`（实战范式 + 已知陷阱） |

## 验证链路

`find-kapp-values.sh` → 根因分析 → 业务门控 → 委托修复 skill → `/validate-package-template`（完整模式） → `/validate-package-version`（bump 后） → 可选远程只读核证。

修复后必须走场景矩阵，不能只做改动点验证；规则见 `references/business-gates.md`。

## Skip

只做文件链定位、且尚未确定修复时，不必加载门控细节。发现旧 key 先排除 chart 版本滞后，再进入结构迁移分支。本 skill 不亲自改模板/jsonform，也不因为被加载就制造修复。
