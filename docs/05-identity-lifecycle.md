# 05. 身份全生命周期与联邦

很多严重的安全事件并非源自认证算法被攻破，而是源自**生命周期管理失效**——例如离职员工的账号未关闭、长期不用的测试 API Key 权限过大、外包人员换项目后仍保留旧库访问权限。

---

## 一、人类身份的 JML 全生命周期

JML（Joiner - Mover - Leaver）是企业身份治理的核心主线：

```mermaid
flowchart LR
    HR["权威源\n(HRIS / 企业 IdP)"]
    HR -->|"入职 (Joiner)"| J["自动建号 + 分配基线角色\n发送首次激活引导"]
    J -->|"调岗/晋升 (Mover)"| M["更新部门/群组属性\n回收旧岗位权限 + 授予新岗位权限"]
    M -->|"离职/终止合作 (Leaver)"| L["即时停用账号 + 吊销全部 Session/Token\n转移资源所有权 + 保留审计归档"]
```

### 各阶段治理要点
1. **入职（Joiner）**：
   - 基于部门、职级、岗位属性自动赋予最小基线权限（Birthright Access），避免人工手工配置导致过度赋权。
2. **变更（Mover）**：
   - **最容易产生权限膨胀（Permission Creep）的环节**。岗位变动时不仅要加新权限，更要自动撤销不再匹配的旧群组/角色。
3. **离职（Leaver）**：
   - **必须实现“一键全链路熔断”**：停用身份 -> 吊销所有活跃 Session 与 Refresh Token -> 禁用个人签发的 PAT / API Key -> 触发资产交接（切忌直接物理删除用户记录，应采用逻辑停用/匿名化以保持历史审计记录完整）。

---

## 二、身份联邦与自动置备（Federation & Provisioning）

### 1. 身份联邦（SSO）：IdP 与 SP 协作
- **IdP（Identity Provider）**：负责校验用户身份并签发断言/令牌的一方（如企业内部的 Okta、Entra ID、飞书，或自建 IAM）。
- **SP / RP（Service Provider / Relying Party）**：依赖 IdP 断言来允许用户登录的业务应用。
- **B2B SaaS 常见能力要求**：
  - **域名验证与自动路由（Home Realm Discovery）**：用户输入邮箱 `alice@acme.com` 后，自动识别所属企业租户并跳转至 Acme 的企业 IdP。
  - **强制 SSO（Enforce SSO）**：开启后，禁止该企业成员再使用本地密码登录（通常为租户管理员保留一个 Break-glass 登录入口以防 IdP 配置出错被锁死）。

### 2. 账号置备模式：JIT vs SCIM 2.0

| 维度 | JIT（Just-In-Time Provisioning） | SCIM 2.0（System for Cross-domain Identity Management） |
| :--- | :--- | :--- |
| **触发时机** | 用户首次通过 SSO 登录时实时创建/更新账号 | 由企业 IdP 后台通过标准 REST API 主动同步 |
| **优点** | 实现简单，无需额外接口开发 | **支持离职自动停用（Deprovisioning）**、支持预先分配群组和权限 |
| **致命局限** | 用户离职不再登录时，下游应用**永远不会收到停用通知** | 需要应用侧实现 `/Users`、`/Groups` 标准接口与幂等同步 |
| **适用建议** | 早期 MVP 或低风险只读应用 | **企业级 B2B SaaS 与内部关键系统的必选项** |

---

## 三、非人类身份（NHI: Non-Human Identity）治理

在云原生与 AI Agent 时代，非人类身份的数量和风险往往超过人类员工。NHI 主要包括四类：

1. **工作负载身份（Workload Identity）**：微服务、容器 Pod、Serverless 函数、CI/CD Runner。
2. **OAuth 应用 / 集成机器人（App / Bot）**：第三方集成应用、Webhook 客户端、飞书/Slack 机器人。
3. **个人访问令牌与 API Key（PAT / API Key）**：开发者或自动化脚本使用的静态凭据。
4. **AI Agent 身份**：自主或半自主调用工具、读写外部数据的智能体。

### NHI 治理五大核心原则

| 原则 | 具体落地实践 |
| :--- | :--- |
| **1. 去静态化（Eliminate Static Secrets）** | 优先使用工作负载身份联邦（如 Kubernetes ServiceAccount Token、GitHub Actions OIDC、AWS IAM Roles / SPIFFE）换取**分钟级短效凭证**，彻底消除长效 AK/SK。 |
| **2. 强制归属人（Mandatory Ownership）** | 每个 Service Account、API Key 必须绑定明确的人类 Owner 或团队；当 Owner 离职时自动触发告警与交接，杜绝无主凭证。 |
| **3. 严格作用域与有效期** | 禁止颁发无过期时间、全租户 Admin 权限的 API Key；强制选择最小 Scope 与资源范围，并支持双密钥平滑轮换。 |
| **4. 区分主体与委派（Delegation / On-Behalf-Of）** | 当微服务或 **AI Agent** 代表某个用户执行操作时，凭证需同时表达“**执行者（Actor）**”与“**被代表者（Subject）**”（参考 RFC 8693 OAuth 2.0 Token Exchange），且最终权限为 **用户权限 ∩ Agent 授权边界** 的交集，防止越权代操作（Confused Deputy）。 |
| **5. 自动休眠与回收** | 统计每个凭证的 `last_used_at` 与调用来源 IP，对超过 N 天（如 90 天）未使用的 API Key 自动告警、禁用并归档。 |

---

## 延伸阅读

- [09. B2B 企业级多租户实战](09-b2b-multi-tenancy.md)（域名认领、BYO IdP 自助配置与账号合并防接管）
- [10. AI Agent 身份与授权专题](10-agentic-iam.md)（RFC 8693 链式委派、权限交集与 Human-in-the-Loop）
- [18. 云原生工作负载身份与零信任实践](18-workload-identity-and-zero-trust.md)（K8s OIDC / GitHub Actions OIDC / SPIFFE）
- [SCIM 2.0 属性映射与主流企业 IdP 兼容指南](../specs/scim/scim-2.0-mapping.md)
