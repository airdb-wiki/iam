# 04. 访问授权体系（AuthZ）

身份认证解决“你是谁”，访问授权解决“**你能做什么**”。随着产品从单租户工具演进为多租户协作平台，授权模型往往是 IAM 中最复杂、也最容易因设计不当而需要重构的部分。

---

## 一、主流授权模型对比与选型

| 模型 | 核心思想 | 优势 | 局限性 | 典型适用场景 |
| :--- | :--- | :--- | :--- | :--- |
| **ACL**（访问控制列表） | 资源直接记录“谁有哪些权限” | 简单直观 | 权限分散难治理，用户/资源增多后维护失控 | 文件共享、简单资源白名单 |
| **RBAC**（基于角色） | `Principal -> Role -> Permission` | 易于理解、方便审计与合规（支持角色层级与 SoD） | 面对数据行级、资源实例级协作容易“角色爆炸” | 后台管理系统、租户级/项目级粗粒度权限 |
| **ABAC**（基于属性） | 根据主体、资源、环境属性动态求值（如部门、敏感等级、IP、时间） | 表达力强，避免角色爆炸 | 策略难以反向查询（“某人能看哪些资源？”）且运维复杂度高 | 合规脱敏、环境约束（仅内网/工作时间）、标签化云资源管控 |
| **ReBAC**（基于关系） | 通过主体与资源间的图关系推导权限（如 Google Zanzibar / OpenFGA） | 天然契合层级继承与细粒度共享（文档/文件夹/团队嵌套） | 需要维护实时关系图（Relation Tuples），引入额外存储与同步成本 | 协作类 SaaS（类似 Google Docs、Notion、GitHub、飞书） |
| **PBAC / Policy-as-Code** | 用声明式策略语言统一表达规则（如 AWS IAM Policy、OPA Rego、Cedar） | 灵活组合 RBAC + ABAC，支持版本管理、测试与显式 Deny | 需要规范策略治理与测试工具链 | 云平台、API 网关、多维度复杂策略评估 |

### 实践选型建议（组合而非互斥）
现代生产系统通常采用 **混合模型（Hybrid AuthZ）**：
- **租户 / 组织管理层**：用 **RBAC**（如 `Tenant Owner`、`Billing Admin`、`Member`）。
- **细粒度业务资源协作层**（文档、文件夹、项目分享）：用 **ReBAC**（如“某文档的 `viewer` 包含其所属文件夹的 `editor` 与直接被分享人”）。
- **全局安全护栏与条件约束**：用 **ABAC / PBAC**（如“标记为 `confidential` 的资源仅允许已完成 MFA 且在公司内网的会话访问”、“Permission Boundary 限制子账号权限上限”）。

---

## 二、策略执行架构（XACML / 零信任标准模式）

```mermaid
flowchart LR
    Req["客户端请求"] --> PEP["PEP (Policy Enforcement Point)\nAPI 网关 / 业务中间件"]
    PEP -->|"Check(Principal, Action, Resource, Context)"| PDP["PDP (Policy Decision Point)\n鉴权决策引擎"]
    PDP <-->|"拉取属性 / 关系元组"| PIP["PIP (Policy Information Point)\n目录 / 资源元数据 / 关系图"]
    PAP["PAP (Policy Administration Point)\n角色与策略管理后台"] -->|"下发策略变更"| PDP
    PDP -->|"Allow / Deny + Reason"| PEP
    PEP -->|"放行"| Biz["上游业务服务"]
    PDP -.-> Audit["审计日志"]
```

- **PEP（策略执行点）**：拦截请求、提取上下文并发起鉴权调用（如 API Gateway、Sidecar 或业务层 SDK 中间件）。
- **PDP（策略决策点）**：根据策略与实时属性计算 `Allow` 或 `Deny`（可集中部署，也可在网关/服务侧内嵌本地评估引擎以追求亚毫秒延迟）。
- **PIP（策略信息点）**：向 PDP 提供决策所需的附加信息（用户所在群组、资源所属租户、关系图、环境风险分）。
- **PAP（策略管理点）**：管理员和租户配置角色、绑定策略的控制台与 API。

---

## 三、关键工程难题与设计要点

### 1. 多租户强隔离（Tenant Isolation）
- **租户边界是硬隔离**：鉴权请求必须显式携带目标 `tenant_id`，策略评估第一关即校验主体是否属于该租户（或具有合法跨租户委托关系）。
- **禁止仅依赖前端传入的租户 ID**：资源归属的 `tenant_id` 必须以服务端数据库或权威元数据为准，防止 IDOR（越权遍历他人租户资源 ID）。

### 2. 粗粒度校验 vs 列表过滤（List Filtering）
- 单对象操作（`GET /docs/{id}`）可直接调用 `Check(user, "doc:read", doc_id)`。
- 列表查询（`GET /docs?page=1`）如果先查全表再逐条调用 PDP 会导致性能崩溃与分页错误。常见解法：
  1. **租户/作用域下推**：在 SQL 查询条件中强制拼入 `tenant_id` 及用户可见的 `project_id` / `group_id` 集合。
  2. **反向索引（ListObjects）**：在 ReBAC 引擎中预计算或查询用户有权访问的资源 ID 集合（适用于结果集可控的场景）。
  3. **策略编译下推（Partial Evaluation）**：将 ABAC 策略编译为数据库查询过滤条件（如 OPA Partial Evaluation）。

### 3. 权限求值优先级与安全护栏
当主体同时命中多条策略（如同时属于多个 Group、挂载多个 Role、存在租户级限制）时，必须定义确定性的求值顺序（参考 AWS IAM 模型）：
1. **显式拒绝（Explicit Deny）最高优先**：任何一层策略显式 Deny，结果必为 Deny。
2. **组织/租户边界（SCP / Permission Boundary）**：即使角色允许，也不可突破上层租户或边界策略允许的最大集合。
3. **显式允许（Explicit Allow）**：主体策略、角色策略或资源策略中至少有一条显式 Allow。
4. **默认拒绝（Implicit Deny）**：其余情况一律拒绝。

### 4. 鉴权性能与一致性权衡
- **本地缓存与版本号**：在服务/网关侧缓存策略与角色映射，通过事件总线推送变更；敏感变更（如降权、移出租户）可通过版本戳（Zookie / Snapshot Token）保证“写后立即可见（Read-Your-Writes）”。
- **禁止将全量细粒度权限塞进 JWT**：JWT 过大会撑爆 HTTP Header，且权限撤销无法即时生效。JWT 应只携带轻量身份声明（`sub`、`tid`、`scope`），细粒度授权由 PDP 动态评估。

---

## 延伸阅读

- [17. 策略即代码（Policy-as-Code）实战](17-policy-as-code-and-dsl.md)（OpenFGA / AWS Cedar / OPA Rego 同场景对比）
- [策略样例与单测代码](../examples/README.md)（OpenFGA 模型、Cedar 策略与 Rego 单元测试）
- [08. API 契约与业务接入指南](08-api-and-integration.md)（`Check` / `BatchCheck` / `ListObjects` 接口契约）
