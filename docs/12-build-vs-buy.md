# 12. 开源与商业方案选型指南（Build vs Buy）

“IAM 应该自研、基于开源改造，还是直接买商业 SaaS？”是几乎所有技术团队都会面临的架构决策。**通用经验：认证与标准协议（AuthN / SSO / SCIM）尽量复用成熟产品或开源组件；贴合业务模型的细粒度授权（AuthZ）与租户编排按需自研或基于专用引擎构建。**

---

## 一、三大路线对比

| 路线 | 代表产品 / 项目 | 优势 | 劣势与风险 | 适用阶段 |
| :--- | :--- | :--- | :--- | :--- |
| **商业 SaaS / IDaaS** | Auth0 (Okta)、Clerk、WorkOS、Microsoft Entra、Authing、AWS Cognito | 上线极快、开箱即用 MFA/Passkey/企业 SSO/SCIM、合规与安全维护外包 | 按 MAU 或企业连接数阶梯涨价（规模化后极贵）、供应商锁定、私有化/国产化交付受限 | 早期创业团队、快速验证 PMF、快速拿下首批 B2B 企业客户 |
| **开源一体化 IAM（自托管）** | Keycloak、Zitadel、Logto、Casdoor、Authentik | 协议支持全（OIDC/SAML/SCIM）、数据完全自主可控、支持私有化部署 | 运维与高可用自担、深度定制 UI/多租户模型时二次开发成本高 | 有私有化部署需求、强数据合规要求、具备一定运维能力的中大型团队 |
| **可组合专业组件 + 轻自研** | **AuthN**：Ory Hydra/Kratos、Dex<br>**AuthZ**：OpenFGA、SpiceDB、OPA、AWS Cedar | 认证与授权解耦、最贴合复杂多租户与细粒度业务模型、架构演进自由度高 | 需要团队具备扎实的协议与安全设计能力，初期研发投入较高 | 平台型产品、大型 SaaS、需要高度定制化权限（ReBAC/ABAC）与 Agentic IAM 的团队 |

---

## 二、主流具体产品/开源项目定位速览

### 1. 认证与企业联邦（AuthN / SSO / SCIM）
- **Auth0 / Okta**：行业老牌标杆，生态与企业合规最全；成本较高。
- **Clerk**：开发者体验极佳，适合现代全栈 Web/SaaS 快速上线 B2C/B2B 组织管理。
- **WorkOS**：专注补齐 B2B 企业级能力（Enterprise SSO、SCIM Directory Sync、Admin Portal），非常适合“已有基础登录、急需卖给大客户”的团队。
- **Keycloak**：Java 生态最成熟的开源 IAM，功能极其全面（OIDC/SAML/LDAP/Kerberos），但资源占用相对重、定制复杂度高。
- **Zitadel / Logto / Casdoor**：新一代云原生开源 IAM（Go / TypeScript），在多租户、现代化 UI、轻量部署与 API-First 方面更友好。
- **Ory（Kratos + Hydra）**：高度模块化、无 UI 绑定的 Go 开源组件，适合想要完全掌控前端体验和业务流程的团队。

### 2. 细粒度授权引擎（AuthZ / PDP）
- **OpenFGA / SpiceDB**：基于 Google Zanzibar 论文的开源 **ReBAC** 引擎，适合文档、文件夹、组织嵌套与共享协作权限。
- **OPA（Open Policy Agent）**：CNCF 毕业项目，使用 Rego 语言实现通用 **ABAC / PBAC**，广泛用于 API 网关、Kubernetes 与微服务策略评估。
- **AWS Cedar**：专门为高频业务鉴权设计的开源策略语言（Rust 实现），性能极高、支持静态形式化验证，非常适合 RBAC + ABAC 混合场景。
- **Casbin**：轻量级嵌入式多语言权限库，适合中小型单体或快速实现 RBAC/ABAC；超大规模分布式多租户下需额外补齐同步与一致性机制。

---

## 三、选型决策树

```mermaid
flowchart TD
    Start["规划 IAM 方案"] --> Q1{"是否必须支持\n私有化部署 / 强数据本地化?"}
    Q1 -->|"是"| Q2{"团队是否需要深度定制\n多租户与细粒度协作权限?"}
    Q1 -->|"否（纯云端 SaaS）"| Q3{"团队处于早期\n追求数周内上线?"}

    Q3 -->|"是"| Buy1["推荐：商业 SaaS\n(Clerk / Auth0 / WorkOS)"]
    Q3 -->|"否（MAU 极大或成本敏感）"| Q2

    Q2 -->|"否（标准 SSO + 基础 RBAC）"| OSS["推荐：开源一体化 IAM\n(Zitadel / Logto / Keycloak)"]
    Q2 -->|"是（复杂 ReBAC/ABAC/Agent）"| Hybrid["推荐：分层组合架构\nAuthN 复用标准 IdP/Ory/WorkOS\n+ AuthZ 引入 OpenFGA/Cedar/OPA\n+ 轻量自研多租户编排层"]
```

---

## 四、选型避坑建议

1. **避免把认证和业务强耦合**：无论选商业 SaaS 还是开源，业务表永远只存你自己的内部 `identity_id`（通过映射表关联外部供应商的 `provider_user_id`），这样未来替换供应商时无需全库大迁移。
2. **算清 3 年 TCO（总拥有成本）**：不仅看商业 SaaS 的账单，也要算清楚自研/自托管的**安全漏洞响应、7×24 Tier-0 运维、合规审计适配**的人力隐性成本。
3. **警惕“只买 AuthN 却拿它硬扛细粒度 AuthZ”**：把成千上万条资源级权限塞进外部 IdP 的 JWT 或 Roles 里，很快就会撞上 Token 大小上限和 API 限流墙。认证与细粒度授权应尽早解耦。
