# 17. 策略即代码（Policy-as-Code）实战：OpenFGA / AWS Cedar / OPA 对比

当授权规则从“几个固定角色”演进到“多租户 + 资源层级共享 + 属性条件 + AI Agent 委派”时，把权限逻辑散落在业务 `if/else` 代码里会迅速失控。**Policy-as-Code（策略即代码）** 将授权规则抽离为可版本化、可单元测试、可灰度发布的声明式模型。

本文用**同一个真实多租户协作场景**，对比当前三大主流引擎（**OpenFGA**、**AWS Cedar**、**OPA Rego**）的写法、优缺点与工程实践。完整可复用样例文件已存放在 [`examples/policies/`](../examples/policies/) 目录。

---

## 一、统一示例业务场景

假设我们要为一个多租户文档协作平台设计鉴权规则：
1. **租户隔离**：所有文档归属某个 `tenant`，跨租户默认严格拒绝。
2. **层级继承**：`document` 归属于 `folder`；拥有 `folder` 的 `editor` 权限即自动拥有该文件夹下所有文档的 `edit` 与 `view` 权限。
3. **直接共享**：文档可被直接分享给特定用户或群组（`group#member`）。
4. **属性与安全护栏**：标记为 `confidential`（机密）的文档，要求会话必须已完成 MFA（`mfa_verified == true`）；已归档文档禁止编辑。
5. **AI Agent 委派约束**：当请求由 AI Agent 代表用户发起（`actor.type == "ai_agent"`）时，Agent 仅允许执行 `view` / `comment`，**禁止直接执行 `delete`**（即使用户本人是文档 Owner）。

---

## 二、三大引擎实现范式对比

### 1. OpenFGA（ReBAC / Zanzibar 风格）
最擅长表达**层级继承、群组嵌套与直接共享关系**（详见 [examples/policies/openfga/model.fga](../examples/policies/openfga/model.fga)）：

```text
model
  schema 1.1

type user
type group
  relations
    define member: [user]

type tenant
  relations
    define admin: [user]
    define member: [user] or admin

type folder
  relations
    define tenant: [tenant]
    define parent: [folder]
    define editor: [user, group#member] or editor from parent or admin from tenant
    define viewer: [user, group#member] or editor or viewer from parent

type document
  relations
    define tenant: [tenant]
    define parent: [folder]
    define owner: [user]
    define editor: [user, group#member] or owner or editor from parent
    define viewer: [user, group#member] or editor or viewer from parent
    define can_view: viewer and member from tenant
    define can_edit: editor and member from tenant
    define can_delete: (owner or admin from tenant) and member from tenant
```

- **强项**：天然支持无限层级文件夹继承、反向查询 `ListObjects`（“列出某用户能看的所有文档”）。
- **短板**：对复杂动态环境条件（如 `mfa_verified`、复杂时间/IP/Agent 护栏）表达力不如 ABAC 引擎（虽已引入 Conditional Tuples，但通常用于关系级条件而非全局护栏）。

### 2. AWS Cedar（RBAC + ABAC 混合声明式策略）
语法清晰、原生支持 `forbid`（显式拒绝优先）和强类型 Schema 静态校验，特别适合**多租户 + 全局护栏 + AI Agent 约束**（详见 [examples/policies/cedar/policies.cedar](../examples/policies/cedar/policies.cedar)）：

```cedar
// 显式拒绝：跨租户一律禁止
forbid (principal, action, resource)
when { principal.tenant_id != resource.tenant_id };

// 显式拒绝：机密文档必须完成 MFA
forbid (principal, action, resource)
when {
  resource.classification == "confidential" &&
  !context.mfa_verified
};

// 显式拒绝：AI Agent 禁止直接删除文档（即使代表 Owner）
forbid (principal, action == Action::"document:delete", resource)
when { context.actor_type == "ai_agent" };

// 允许：文档 Owner 或租户管理员可执行编辑与删除
permit (
  principal,
  action in [Action::"document:view", Action::"document:edit", Action::"document:delete"],
  resource
)
when {
  resource.owner_id == principal.id ||
  principal in Group::"tenant_admins"
};
```

- **强项**：`forbid` 永远覆盖 `permit` 的语义与安全直觉完全一致；支持自动数学分析（检查策略等价性、冗余与越权）；执行极快且保证终止（图灵不完备，不会死循环）。
- **短板**：不内置分布式关系图存储，多层文件夹继承通常需要在外部预先展开 `parents` 实体集合传入或与 ReBAC 引擎配合。

### 3. OPA Rego（通用 Policy-as-Code 引擎）
表达力极强，适合**网关层统一策略、复杂 JSON 上下文评估与 K8s/基础设施合规**（详见 [examples/policies/opa/authz.rego](../examples/policies/opa/authz.rego)）：

```rego
package iam.authz

default allow := false

# 显式拒绝规则集合
deny contains "cross_tenant_access" if {
    input.principal.tenant_id != input.resource.tenant_id
}

deny contains "mfa_required_for_confidential" if {
    input.resource.classification == "confidential"
    not input.context.mfa_verified
}

deny contains "agent_cannot_delete" if {
    input.context.actor_type == "ai_agent"
    input.action == "document:delete"
}

# 允许条件：无任何 deny 且命中 permit 规则
allow if {
    count(deny) == 0
    permit
}
```

- **强项**：CNCF 事实标准，生态极其丰富，支持 `Partial Evaluation` 将策略下推为 SQL 过滤条件，也能返回结构化的 `deny` 原因集合便于排错与审计。
- **短板**：Rego 是 Datalog 风格声明式语言，团队初期学习曲线高于 Cedar；超大规模图关系遍历需外部同步数据，内存占用需精细控制。

---

## 三、选型对比矩阵与组合模式

| 维度 | OpenFGA / SpiceDB | AWS Cedar | OPA (Rego) |
| :--- | :--- | :--- | :--- |
| **核心范式** | ReBAC（图关系推导） | RBAC + ABAC | 通用 ABAC / PBAC |
| **原生层级共享 / 列表反查** | **极强**（内置关系图与 `ListObjects`） | 弱（需外部提供实体集合） | 中（支持 Partial Eval） |
| **显式拒绝 / 全局护栏** | 弱（主要为正向关系推导） | **极强**（原生 `forbid` + 形式化验证） | **强**（可自定义 `deny` 规则与原因） |
| **学习与维护成本** | 中（需理解图建模与 Tuple 同步） | **低**（语法直观、Schema 强校验） | 中高（Rego 思维模式独特） |
| **典型定位** | 协作类 SaaS 资源权限核心 | 应用层细粒度授权与安全护栏 | API 网关、微服务、云原生统一策略 |

> **最佳实践组合**：大规模复杂平台常采用 **“双层组合”**：
> 1. **网关/入口安全护栏层（Cedar 或 OPA）**：校验租户归属、MFA、IP 白名单、AI Agent 禁区、Permission Boundary；
> 2. **业务协作关系层（OpenFGA / SpiceDB）**：校验用户对具体 `folder/document/project` 的继承与共享关系。

---

## 四、Policy-as-Code 工程化治理流水线

策略变更等同于代码发布，必须走完整的 **GitOps + CI/CD** 流程：

1. **版本化管理**：策略文件与 Schema 纳入 Git 仓库，敏感护栏修改需安全团队 CODEOWNERS 审批。
2. **强制单元测试矩阵（Policy Testing）**：每次 PR 自动运行正向用例（应放行）与负向安全用例（跨租户、无 MFA、AI Agent 删库必须拒绝），阻止“改一条策略意外放开全站权限”的事故。
3. **Shadow Mode 灰度**：高危策略先以影子模式上线，对比新旧策略决策差异并告警，确认 0 误杀后再切换生效。
4. **决策日志与可解释性**：每次鉴权输出 `decision_id` 与命中规则名（如 `deny:mfa_required_for_confidential`），确保线上 403 问题可在 1 分钟内定位根因。
