# 01. IAM 的边界（Scope）与核心问题

在规划或建设 IAM 系统时，最容易踩的坑不是技术实现，而是**边界不清**：要么把 IAM 做成无所不包的“大泥球”（塞入 HR、业务审批流、计费逻辑），要么做得过于单薄（仅有一个登录页，缺少生命周期、机器身份和审计能力）。

本文系统梳理 IAM 的 **能力范围（In Scope）**、**外部边界（Out of Scope）**、**核心要解决的问题** 以及 **不同业务场景下的差异**。

---

## 一、IAM 的核心 Scope（In Scope）

一个完整、现代化的 IAM 体系通常涵盖以下 **7 大核心域**：

```mermaid
flowchart TB
    IAM["IAM 核心能力域 (Scope)"]
    IAM --> D1["1. 身份目录与建模\nIdentity & Directory"]
    IAM --> D2["2. 身份认证\nAuthentication (AuthN)"]
    IAM --> D3["3. 访问授权\nAuthorization (AuthZ)"]
    IAM --> D4["4. 联邦与单点登录\nFederation & SSO"]
    IAM --> D5["5. 生命周期与置备\nLifecycle & Provisioning"]
    IAM --> D6["6. 非人类身份管理\nNHI / Workload Identity"]
    IAM --> D7["7. 治理、审计与特权管理\nIGA, Audit & PAM"]
```

### 1. 身份目录与建模（Identity & Directory）
- **统一主体模型**：统一抽象人（员工、客户、合作伙伴）与非人（服务、应用、API Client、AI Agent）的身份标识（Global Unique Principal ID）。
- **租户与组织关系**：支持多租户（Tenant / Organization）、部门/群组（Group）、成员关系（Membership）及身份属性（Profile / Claims）。
- **身份合并与映射**：支持同一自然人绑定多个登录标识（手机号、邮箱、第三方账号、企业工号）的账号关联与去重。

### 2. 身份认证（Authentication, AuthN）
- **多形态登录凭证**：密码、短信/邮箱 OTP、TOTP、WebAuthn / Passkey（生物识别/硬件密钥）、Magic Link、mTLS 证书、密钥对等。
- **多因素认证（MFA）与自适应认证**：根据设备、IP、地理位置、操作敏感度动态触发二次验证（Step-up Auth）。
- **会话与令牌管理**：Session 签发、刷新、滑动过期、单点登出（SLO）、强制踢下线与吊销（Revocation）。

### 3. 访问授权（Authorization, AuthZ）
- **权限建模**：支持 RBAC（基于角色）、ABAC（基于属性）、ReBAC（基于关系）等模型及其组合。
- **策略管理与评估**：定义资源的 Action/Permission 集合，提供低延迟、高可用的鉴权判定（Allow / Deny）。
- **委派与范围限制**：支持 OAuth Scope 授权、临时授权（STS / AssumeRole）、权限边界（Permission Boundary）。

### 4. 身份联邦与单点登录（Federation & SSO）
- **作为 IdP（Identity Provider）**：对外通过 OIDC / OAuth 2.0 / SAML 2.0 为内部或生态应用提供统一登录。
- **作为 SP / Broker（Identity Broker）**：接入外部企业 IdP（如 Okta、Microsoft Entra ID、飞书、钉钉、Google Workspace）或社交登录（GitHub、Google、微信）。

### 5. 身份全生命周期管理（Lifecycle & Provisioning）
- **JML 自动化**：围绕入职（Joiner）、转岗/变更（Mover）、离职/停用（Leaver）自动完成账号创建、权限调整、冻结与回收。
- **账号置备与同步**：通过 SCIM 2.0、JIT（Just-In-Time）置备、目录同步将身份与群组同步到下游应用。

### 6. 非人类身份管理（NHI: Non-Human Identity）
- **服务账号与凭证**：Service Account、OAuth Client、Personal Access Token (PAT)、API Key 的签发、权限约束与轮换。
- **工作负载身份（Workload Identity）**：消除静态长效 AK/SK，通过 OIDC Federation / SPIFFE 等机制签发短效临时凭证。
- **AI Agent 身份与委派**：区分“用户本人操作”与“Agent 代表用户操作（On-Behalf-Of）”，限定 Agent 的工具调用边界与有效时长。

### 7. 身份治理、特权管理与审计（IGA, PAM & Audit）
- **全链路审计**：记录认证事件、授权变更、关键鉴权决策、凭证签发/吊销等不可篡改日志。
- **特权访问管理（PAM）**：高危权限默认不常驻，采用按需申请（JIT Elevation）、限时生效与应急破冰账号（Break-glass）。
- **权限治理（IGA）**：定期权限复核（Access Review）、职责分离（SoD, Separation of Duties）检测、僵尸账号清理。

---

## 二、IAM 的外部边界（Out of Scope）

明确“**什么不是 IAM**”能有效避免系统边界腐化：

| 相邻领域 | 容易混淆的点 | 为什么不属于 IAM / 正确协作方式 |
| :--- | :--- | :--- |
| **HRIS / CRM 系统** | 员工档案、组织汇报线、客户资料 | HRIS/CRM 是**业务主数据权威源（Source of Truth）**；IAM 只同步认证与授权所需的最小属性，不管理薪资、考勤、客户商机。 |
| **业务审批流 / 工单系统** | 权限申请的审批链条 | IAM 提供“策略变更接口”和“权限目录”；复杂的企业级审批流程可由外部工单/OA 驱动，审批通过后回调 IAM 执行赋权。 |
| **业务计费与套餐配额（Billing / Entitlement）** | “免费版只能建 3 个项目” | IAM 判断**身份有没有权限做操作**；商业化配额、用量限制属于计费/订阅系统（Entitlement）。两者常在网关层协同，但语义应解耦。 |
| **密钥与机密托管（KMS / Vault）** | 数据库密码、第三方 Webhook Secret、加密主密钥 | IAM 负责**鉴权谁可以访问某个 Secret**，但不替代 KMS/Vault 做加解密硬件保护或通用业务机密存储。 |
| **网络安全（WAF / Firewall / DDoS）** | L3/L4/L7 流量清洗、IP 黑名单 | 网络防护在边界拦截恶意流量；IAM 聚焦身份层信任，可将风控信号接入自适应认证。 |
| **安全运营中心（SIEM / SOC）** | 跨系统威胁关联分析、告警响应 | IAM 负责产出标准化的高质量审计事件并投递给 SIEM，不替代 SOC 做全网关联分析。 |
| **细粒度业务状态机校验** | “已归档的订单不允许修改” | 这是**业务规则（Domain Logic）**，应由业务服务自身校验，不应塞进 IAM 策略引擎。 |

> **经验法则**：如果一条规则回答的是「**谁（Principal）能不能对哪个资源（Resource）做某个动作（Action）**」，它属于 IAM；如果回答的是「**这个业务对象当前状态是否允许流转**」或「**客户付了多少钱能用多少额度**」，它属于业务领域或计费系统。

---

## 三、IAM 需要解决的 8 类核心问题

### 1. 身份孤岛与体验割裂（Identity Sprawl）
- **痛点**：每个应用各自维护一套用户表和登录体系，用户需要记几十套密码，跨应用切换反复登录，企业无法统一管控。
- **IAM 解法**：统一身份源 + SSO 单点登录 + 标准联邦协议（OIDC / SAML）。

### 2. 越权访问与权限膨胀（Over-Privileged & Permission Creep）
- **痛点**：研发/运营人员随时间推移不断累加权限却从不回收；一旦单个账号或接口失守，攻击者可横向访问全量数据（缺乏最小权限与租户隔离）。
- **IAM 解法**：最小权限原则（Least Privilege）、细粒度授权模型（RBAC/ABAC/ReBAC）、多租户强隔离、定期 Access Review 与 JIT 临时提权。

### 3. 凭证泄露与账号接管（Account Takeover, ATO）
- **痛点**：弱口令、撞库、钓鱼邮件、静态 AK/SK 硬编码提交到代码库，是绝大多数安全事件的源头。
- **IAM 解法**：强制 MFA、推广抗钓鱼的 Passkey/WebAuthn、短效令牌（Short-lived Tokens）+ 刷新轮换、异常登录风控、消除静态长期密钥。

### 4. 离职滞留与僵尸账号（Orphan & Zombie Accounts）
- **痛点**：员工离职、外包结束或项目下线后，部分系统的账号和 API Key 未及时回收，成为长期隐蔽后门。
- **IAM 解法**：与 HR/企业 IdP 打通 JML 生命周期、SCIM 自动停用、会话全局实时吊销、长期未活跃账号/凭证自动过期。

### 5. 多租户与跨组织协作复杂度（Multi-Tenancy & B2B）
- **痛点**：SaaS 场景下，同一用户可能同时属于多个企业/工作空间，且在不同企业拥有不同角色；大客户还要求对接自己的企业 IdP（BYO IdP）与域名强制 SSO。
- **IAM 解法**：将「全局用户身份（User）」与「租户成员关系（Tenant Membership）」解耦，支持租户级 IdP 联邦、租户级安全策略（如强制 MFA、会话时长）与严格数据隔离。

### 6. 机器与 AI Agent 身份失控（NHI Explosion）
- **痛点**：微服务、CI/CD 流水线、自动化脚本、AI Agent 的数量往往是人类员工的 10~50 倍，普遍存在共享账号、永久 Token、权限过大且无归属人（Owner）的问题。
- **IAM 解法**：为每个工作负载/Agent 建立独立一等公民身份、强制绑定责任人（Owner）、使用工作负载联邦签发短效凭证、支持委派授权（Delegation / On-Behalf-Of）与明确作用域。

### 7. 安全与研发效率的冲突（Developer Friction）
- **痛点**：各业务线重复造鉴权轮子，标准不一、漏洞频出；或者安全流程过于繁琐，导致业务绕过平台私建后门。
- **IAM 解法**：提供开箱即用的 SDK、网关统一认证、标准化协议与自助式控制台，让“安全路径成为最省力的路径”。

### 8. 合规要求与事后追责困难（Compliance & Auditability）
- **痛点**：发生数据泄露或误操作时，查不清是谁在什么时候改了权限、谁访问了敏感数据，无法满足 SOC 2、ISO 27001、GDPR、等保 2.0 等审计要求。
- **IAM 解法**：全链路标准化审计日志、不可篡改存储、职责分离（SoD）策略检查、可导出的权限快照与审计报表。

---

## 四、四大核心场景的 Scope 侧重点

不同产品形态对 IAM 的侧重点差异极大，建设前必须先明确目标场景：

| 维度 | B2E（企业内部员工） | B2B SaaS（企业客户） | B2C（消费级用户） | NHI（服务 / 机器 / Agent） |
| :--- | :--- | :--- | :--- | :--- |
| **典型用户** | 员工、外包、管理员 | 客户企业的成员与 IT 管理员 | 个人消费者 | 微服务、CI/CD、Bot、AI Agent |
| **用户规模** | 百 ~ 十万级 | 万 ~ 千万级（多租户） | 百万 ~ 亿级 | 远超人类数量，高并发 |
| **核心诉求** | SSO、HR 联动 JML、PAM、内网零信任、合规审计 | 多租户隔离、企业级 SSO/SCIM、自定义角色、委托管理 | 注册转化率、社交登录、风控防刷、低延迟高并发 | 无静态密钥、短效凭证、最小权限、归属人治理、调用链溯源 |
| **典型协议/技术** | SAML 2.0、OIDC、LDAP、SCIM、Kerberos | OIDC、SAML 2.0、SCIM 2.0、RBAC/ReBAC | OAuth 2.0、OIDC、Passkey、SMS/社交登录 | OAuth2 Client Credentials、Workload Identity (OIDC/SPIFFE)、mTLS |

---

## 五、分阶段落地建议（演进路线）

如果是从零建设 IAM，不建议一步到位做全量能力，推荐按成熟度分 3 个阶段推进：

1. **P0（基础可用）**：统一身份目录 + 标准登录（OIDC/OAuth 2.0）+ 基础 RBAC + 多租户隔离 + 关键操作审计日志。
2. **P1（企业级与安全加固）**：MFA / Passkey + 外部 IdP 联邦（SSO）+ Service Account / API Key 治理 + 会话吊销与风控 + 细粒度授权（ABAC / ReBAC）。
3. **P2（大规模治理与零信任）**：SCIM 自动化生命周期 + Workload Identity（去静态密钥）+ PAM / JIT 临时提权 + Access Review / SoD 合规闭环 + AI Agent 委派授权。
