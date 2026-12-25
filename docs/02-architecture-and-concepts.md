# 02. 核心概念与系统架构

建立清晰的领域词汇表与分层架构，是避免 IAM 设计混乱的前提。本文定义 IAM 的核心领域模型、4A 框架映射以及控制面与数据面的架构拆分。

---

## 一、核心领域模型与术语

| 概念 | 英文 | 定义与说明 |
| :--- | :--- | :--- |
| **主体** | **Principal** | 发起访问请求的实体抽象，包括人类用户（User）、服务账号（Service Account）、工作负载（Workload）或 AI Agent。 |
| **身份** | **Identity** | 主体在系统中的逻辑表示，包含唯一标识（`sub` / `principal_id`）及基本属性。 |
| **账号 / 登录标识** | **Account / Identifier** | 用于定位某个身份的外部标识，如邮箱、手机号、用户名、外部 IdP 的 `external_id`。一个 Identity 可绑定多个 Identifier。 |
| **凭证** | **Credential** | 用于证明主体身份的秘密或物理因子，如密码哈希、Passkey 公钥、TOTP 密钥、客户端密钥、X.509 证书。 |
| **租户 / 组织** | **Tenant / Organization** | 资源与权限的隔离边界。在多租户 SaaS 中，一个全局 Identity 可通过 Membership 加入多个 Tenant。 |
| **群组** | **Group** | 主体的集合，用于批量授权（例如“后端研发组”、“财务审批组”），通常支持从企业目录同步。 |
| **资源** | **Resource** | 被访问和保护的对象（如项目、文档、数据库实例、API 端点），通常以层级 URI/ARN 标识（如 `urn:app:tenant-1:project:p-42`）。 |
| **操作** | **Action / Permission** | 对资源执行的具体动作（如 `doc:read`、`project:delete`、`billing:export`）。 |
| **角色** | **Role** | 一组权限（或策略）的命名集合，用于将主体与权限解耦。 |
| **策略** | **Policy** | 定义访问控制规则的结构化声明（包含 Effect、Principal、Action、Resource、Condition）。 |
| **会话 / 令牌** | **Session / Token** | 认证成功后颁发的短期上下文证明，用于后续请求免重复输入凭证。 |

### 实体关系图（ER Diagram）

```mermaid
erDiagram
    TENANT ||--o{ MEMBERSHIP : "contains"
    IDENTITY ||--o{ MEMBERSHIP : "joins"
    IDENTITY ||--o{ CREDENTIAL : "owns"
    IDENTITY ||--o{ EXTERNAL_LINK : "federates"
    TENANT ||--o{ GROUP : "defines"
    MEMBERSHIP }o--o{ GROUP : "belongs_to"
    TENANT ||--o{ ROLE : "defines"
    ROLE }o--o{ POLICY : "attaches"
    MEMBERSHIP }o--o{ ROLE : "assigned"
    GROUP }o--o{ ROLE : "assigned"
    TENANT ||--o{ RESOURCE : "owns"
    IDENTITY ||--o{ SESSION : "holds"
    IDENTITY ||--o{ AUDIT_EVENT : "triggers"
```

> **关键设计原则**：将 **Identity（全局身份）** 与 **Membership（租户内成员身份）** 分离。这样同一用户切换组织时无需重复注册账号，同时每个租户内的角色、停用状态和安全策略完全隔离。

---

## 二、IAM 总体分层架构

生产级 IAM 系统应明确区分 **控制面（Control Plane）** 与 **数据面（Data Plane）**，以满足高可用、低延迟与强一致性的不同要求。

```mermaid
flowchart TB
    subgraph Clients["接入端"]
        Web["Web / Mobile App"]
        CLI["CLI / SDK"]
        Svc["Microservices / AI Agents"]
        ExtIdP["外部企业 IdP (Okta / Entra / 飞书)"]
    end

    subgraph DataPlane["数据面 Data Plane (高并发 / 低延迟 / 读多写少)"]
        GW["API Gateway / PEP\n令牌校验 & 鉴权拦截"]
        AuthN["AuthN Engine\n登录 / MFA / OIDC / SAML / Token 签发"]
        PDP["AuthZ Engine (PDP)\nRBAC / ABAC / ReBAC 策略判定"]
        Cache["分布式缓存 / 本地策略快照\nJWKS / Revocation / Policy Cache"]
    end

    subgraph ControlPlane["控制面 Control Plane (强一致 / 可审计 / 写密集)"]
        Dir["身份与组织目录\nIdentity / Tenant / Group"]
        Life["生命周期与置备\nSCIM / JML / JIT"]
        PolMgmt["策略与角色管理 (PAP)\nRole / Policy / Entitlement"]
        PAM["特权管理 (PAM)\nJIT 提权 / Break-glass"]
    end

    subgraph Observability["审计与风控层"]
        Audit["不可篡改审计日志\nAudit Log Pipeline"]
        Risk["风控与异常检测\nRisk Engine / SIEM"]
    end

    Web & CLI & Svc --> GW
    Web --> AuthN
    ExtIdP <--> AuthN
    GW --> PDP
    AuthN --> Cache
    PDP --> Cache
    ControlPlane -->|"变更广播 / 增量同步"| Cache
    AuthN & PDP & ControlPlane --> Audit
    Audit --> Risk
    Risk -.->|"风控信号 / 自适应 MFA"| AuthN
```

### 控制面 vs 数据面设计要点

| 维度 | 控制面（Control Plane） | 数据面（Data Plane） |
| :--- | :--- | :--- |
| **典型操作** | 创建用户、修改角色权限、配置 SSO、SCIM 同步、审批提权 | 校验 Token、执行 `Check(principal, action, resource)`、签发短效 Token |
| **流量特征** | 写多于读、QPS 较低 | 极高 QPS、每次业务请求都可能触发 |
| **延迟要求** | 百毫秒级可接受 | 毫秒级（通常 P99 < 5~20ms） |
| **一致性要求** | 强一致（ACID 事务） | 最终一致（但**吊销/封禁**需秒级生效） |
| **容错策略** | 故障时不允许脏写 | 尽量无状态、支持边缘缓存（如 JWKS 公钥缓存）、支持故障隔离（Fail-Closed 为默认安全原则） |

---

## 三、核心设计原则

1. **默认拒绝（Default Deny / Fail-Closed）**：未显式允许的操作一律拒绝；显式拒绝（Explicit Deny）优先级高于允许（Allow）。
2. **身份与凭证分离**：永不在日志、URL 或业务表中明文存储凭证；主体标识应使用不可变的内部 ID（如 UUID/ULID），而非会变更的邮箱或手机号。
3. **短效优先（Short-Lived by Default）**：访问令牌与机器凭证尽量短效、可自动续期和轮换，缩小泄露窗口。
4. **标准协议优先**：对外联邦与认证优先遵循 OIDC、OAuth 2.0、SAML 2.0、SCIM 2.0、WebAuthn 等开放标准，避免发明私有加密认证协议。
5. **可解释性（Explainability）**：鉴权结果不仅返回 `Allow/Deny`，在审计与调试模式中还应能回答“**命中了哪条策略或哪条关系链**”，否则权限系统规模变大后将无法排查问题。
