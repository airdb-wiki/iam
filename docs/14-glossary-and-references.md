# 14. 术语表与标准/RFC 索引

本页集中整理 IAM 领域高频缩写、专业术语以及值得精读的国际标准、RFC 与经典论文，方便查阅与团队对齐词汇。

---

## 一、核心术语速查表

| 缩写 / 术语 | 英文全称 | 简明释义 |
| :--- | :--- | :--- |
| **4A** | Account, Authentication, Authorization, Audit | 账号、认证、授权、审计——IAM 的四大支柱 |
| **ABAC** | Attribute-Based Access Control | 基于属性（主体/资源/环境）动态求值的访问控制 |
| **ACL** | Access Control List | 直接挂载在资源上的访问控制列表 |
| **AiTM** | Adversary-in-the-Middle | 中间人反向代理钓鱼攻击，可绕过传统短信/TOTP MFA |
| **ATO** | Account Takeover | 账号接管攻击 |
| **AuthN / AuthZ** | Authentication / Authorization | 身份认证（证明你是谁）/ 访问授权（决定你能做什么） |
| **BFF** | Backend-for-Frontend | 面向前端的后端代理层，常用于浏览器端安全托管 Session/Token |
| **BOLA / IDOR** | Broken Object Level Authorization / Insecure Direct Object Reference | 对象级越权漏洞（篡改对象 ID 访问他人数据） |
| **Break-glass** | Break-glass Account | 应急破冰账号，仅在主 IdP 或 SSO 完全故障时启用的离线特权通道 |
| **BYO IdP** | Bring Your Own Identity Provider | B2B 客户自带企业身份提供商（如 Okta、Entra ID）接入 SaaS |
| **CIAM** | Customer Identity and Access Management | 面向外部客户（B2C / B2B）的身份与访问管理 |
| **Confused Deputy** | Confused Deputy Problem | 混淆代理人问题：低权限主体诱导高权限服务或 AI Agent 越权代为执行操作 |
| **FIDO2 / WebAuthn** | Fast Identity Online 2 / Web Authentication | 基于非对称密钥与域名绑定的抗钓鱼无密码认证标准（Passkey 底层协议） |
| **HITL** | Human-in-the-Loop | 人工介入确认，常用于 AI Agent 高危动作的二次审批 |
| **HRD** | Home Realm Discovery | 根据用户邮箱域名自动识别归属租户并路由至对应 IdP |
| **IdP** | Identity Provider | 身份提供商，负责认证用户并签发身份断言/令牌 |
| **IGA** | Identity Governance and Administration | 身份治理与管理（权限复核、生命周期、合规审计、职责分离） |
| **JIT** | Just-In-Time (Provisioning / Elevation) | 按需即时：可指首次登录自动建号（JIT 置备），或按需限时提权（JIT 特权） |
| **JML** | Joiner - Mover - Leaver | 员工入职、调岗变更、离职的全生命周期流程 |
| **JWKS** | JSON Web Key Set | 标准公钥集合格式（`/.well-known/jwks.json`），用于 JWT 验签与密钥轮换 |
| **JWT** | JSON Web Token | 自包含的签名（或加密）令牌格式 |
| **MFA** | Multi-Factor Authentication | 多因素认证 |
| **mTLS** | Mutual TLS | 双向 TLS 认证，客户端与服务端互相校验 X.509 证书 |
| **NHI** | Non-Human Identity | 非人类身份（服务账号、工作负载、API Client、Bot、AI Agent） |
| **OIDC** | OpenID Connect | 构建在 OAuth 2.0 之上的现代身份认证协议层 |
| **PAM** | Privileged Access Management | 特权访问管理（管住高危管理员与运维权限） |
| **PAP / PDP / PEP / PIP** | Policy Administration / Decision / Enforcement / Information Point | 策略管理点 / 决策点 / 执行点 / 信息点（标准授权架构角色） |
| **PAT** | Personal Access Token | 个人访问令牌（常见于开发者 CLI / Git / API 场景） |
| **PBAC** | Policy-Based Access Control | 基于声明式策略（Policy-as-Code）的访问控制 |
| **PKCE** | Proof Key for Code Exchange | OAuth 2.0 授权码防截获扩展（RFC 7636），现代所有客户端强制推荐 |
| **RBAC** | Role-Based Access Control | 基于角色的访问控制 |
| **ReBAC** | Relationship-Based Access Control | 基于主体与资源间图关系的访问控制（以 Google Zanzibar 为代表） |
| **RLS** | Row-Level Security | 数据库行级安全策略，常用于强化多租户数据隔离 |
| **RP / SP** | Relying Party / Service Provider | 依赖方（OIDC 术语）/ 服务提供商（SAML 术语），即接入 IdP 的业务应用 |
| **SAML 2.0** | Security Assertion Markup Language 2.0 | 基于 XML 的企业级联邦单点登录标准协议 |
| **SCIM 2.0** | System for Cross-domain Identity Management | 跨域用户与群组自动同步置备标准协议 |
| **SLO** | Single Logout / Service Level Objective | 认证语境指单点登出；运维语境指服务级别目标 |
| **SoD** | Separation of Duties | 职责分离原则，防止单一身份同时掌握互斥高危权限 |
| **SPIFFE / SPIRE** | Secure Production Identity Framework for Everyone | 云原生跨平台工作负载身份标准与实现 |
| **SSO** | Single Sign-On | 单点登录 |
| **STS** | Security Token Service | 安全令牌服务，负责签发短效临时凭证或执行令牌交换 |
| **ZSP** | Zero Standing Privileges | 零常驻特权原则（高危权限默认不常驻，按需临时申请） |

---

## 二、关键国际标准、RFC 与经典资料索引

### 1. OAuth 2.0 / OIDC 与令牌相关
- **RFC 6749**：The OAuth 2.0 Authorization Framework（OAuth 2.0 核心规范）
- **RFC 7636**：Proof Key for Code Exchange (PKCE)
- **RFC 7519 / 7517**：JSON Web Token (JWT) / JSON Web Key (JWK)
- **RFC 7009 / 7662**：OAuth 2.0 Token Revocation / Token Introspection
- **RFC 8693**：OAuth 2.0 Token Exchange（服务间委派、AI Agent `act` 链式委派核心标准）
- **RFC 9700**：Best Current Practice for OAuth 2.0 Security（OAuth 2.0 现代安全最佳实践，废弃 Implicit / ROPC）
- **OAuth 2.1 Draft**：整合 PKCE 与现代安全基线的下一代 OAuth 规范
- **OpenID Connect Core 1.0**：OIDC 核心认证协议规范

### 2. 企业联邦、无密码与目录置备
- **OASIS SAML 2.0 Core & Profiles**：企业级 SAML 单点登录规范
- **W3C WebAuthn Level 2/3 & FIDO2 CTAP2**：Passkey 与硬件安全密钥规范
- **RFC 7643 / 7644**：SCIM 2.0 Core Schema 与 Protocol（企业用户/群组自动置备）

### 3. 授权架构、安全基线与经典论文
- **NIST SP 800-63B / 63-4**：Digital Identity Guidelines（现代密码策略、MFA 等级 AAL1/2/3 与认证权威指南）
- **NIST SP 800-207**：Zero Trust Architecture（零信任架构标准，定义 PEP/PDP 等核心组件）
- **Google Zanzibar Paper (USENIX ATC 2019)**：*Zanzibar: Google's Consistent, Global Authorization System*（现代 ReBAC 引擎鼻祖）
- **OWASP API Security Top 10**：重点关注 `API1: BOLA`、`API2: Broken Authentication`、`API5: Broken Function Level Authorization`
- **SPIFFE Specification**：云原生工作负载身份（SVID）规范
