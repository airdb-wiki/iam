# IAM（Identity and Access Management）知识库与工程参考

本仓库是一套面向架构师、平台研发、安全团队与产品经理的 **IAM（身份与访问管理）全栈文档与工程规范库**，覆盖从边界定义、4A 核心体系、协议与密码学工程、多租户与 AI Agent 进阶专题，到可直接复用的 **PostgreSQL DDL、OpenAPI 3.1 契约、Policy-as-Code 策略样例、运维 Runbook 与安全评审清单**。

## 什么是 IAM？

一句话概括：**确保「正确的身份（Who）」，在「正确的上下文（Context）」下，以「最小必要权限（What）」，访问「正确的资源（Resource）」，并且全过程「可审计、可追溯（Audit）」。**

| 4A 维度 | 英文 | 核心问题 |
| :--- | :--- | :--- |
| **账号管理** | **Account** | 谁存在？身份从哪来、如何变更、何时注销？ |
| **身份认证** | **Authentication (AuthN)** | 你如何证明「你是你」？ |
| **访问授权** | **Authorization (AuthZ)** | 你被允许对哪些资源执行什么操作？ |
| **安全审计** | **Audit** | 谁在什么时候、从哪里、对什么做了什么、结果如何？ |

---

## 仓库结构全景

```text
.
├── README.md                 # 总览与按角色阅读导航
├── docs/                     # 20 篇体系化专题文档（基础 → 核心 → 工程 → 深度专题）
├── specs/                    # 可落地规范：PostgreSQL DDL / OpenAPI 3.1 / SCIM 2.0 兼容指南
├── examples/                 # Policy-as-Code 样例与单测：OpenFGA / AWS Cedar / OPA Rego
├── runbooks/                 # Tier-0 一线运维与安全应急 SOP（密钥轮换 / ATO 止血 / Break-glass）
└── checklists/               # 企业安全问卷自查表 & 新服务接入上线验收单
```

---

## 一、体系化文档目录（`docs/` 共 20 篇）

### 基础与架构
1. [01. IAM 的边界（Scope）与核心问题](docs/01-scope-and-problems.md) — In/Out of Scope、8 类核心问题、B2E/B2B/B2C/NHI 场景与演进路线
2. [02. 核心概念与系统架构](docs/02-architecture-and-concepts.md) — 领域模型 ER 图、控制面与数据面拆分及核心设计原则

### 四大核心支柱（4A）
3. [03. 身份认证体系（AuthN）](docs/03-authentication.md) — 认证因子演进、Session vs JWT、Refresh Rotation 与协议选型
4. [04. 访问授权体系（AuthZ）](docs/04-authorization.md) — ACL/RBAC/ABAC/ReBAC/PBAC 对比、PEP/PDP 架构与多租户隔离
5. [05. 身份全生命周期与联邦](docs/05-identity-lifecycle.md) — JML 自动化、SSO、SCIM 2.0 vs JIT、非人类身份（NHI）治理
6. [06. 安全治理、风控与合规](docs/06-security-and-governance.md) — 5W1H 审计日志、PAM/JIT/Break-glass、攻击防护与合规框架

### 工程实现与进阶专题
7. [07. 数据模型与存储设计](docs/07-data-model-and-schema.md) — 核心表 Schema、索引策略、存储引擎分工与 RLS 隔离
8. [08. API 契约与业务接入指南](docs/08-api-and-integration.md) — OIDC / PDP / SCIM / 控制面接口全景、网关与业务分工、JWT 最小化规范
9. [09. B2B 企业级多租户实战](docs/09-b2b-multi-tenancy.md) — 域名验证与 HRD、BYO IdP 自助配置、账号合并防接管与自定义角色
10. [10. AI Agent 身份与授权专题（Agentic IAM）](docs/10-agentic-iam.md) — 自主型 vs 委派型 Agent、RFC 8693 链式委派、权限交集与 HITL 审批
11. [11. 高可用、性能与运维工程](docs/11-reliability-and-ops.md) — Tier-0 SLO、JWKS 零中断轮换、多活一致性、Fail-Closed 降级与防雪崩

### 选型、迁移与参考
12. [12. 开源与商业方案选型指南（Build vs Buy）](docs/12-build-vs-buy.md) — Auth0/Clerk/WorkOS/Keycloak/Zitadel/Logto/Ory/OpenFGA/OPA/Cedar 对比与决策树
13. [13. 存量系统迁移指南（Migration Playbook）](docs/13-migration-playbook.md) — 影子双写、惰性迁密（Lazy Migration）、双轨验签与 Shadow AuthZ 灰度切流
14. [14. 术语表与标准/RFC 索引](docs/14-glossary-and-references.md) — 高频术语速查表与核心 RFC / NIST / 经典论文索引

### 深度技术专题
15. [15. OAuth 2.0 / 2.1 与 OIDC 协议深度拆解](docs/15-oauth2-oidc-deep-dive.md) — OAuth 2.1 收紧项、Device Flow、PAR、DPoP、SLO 与高频陷阱
16. [16. Passkey / WebAuthn 与现代 MFA 工程实践](docs/16-passkeys-and-mfa-engineering.md) — 服务端 6 条校验铁律、Synced vs Device-Bound、TOTP 防重放与账号恢复
17. [17. 策略即代码（Policy-as-Code）实战](docs/17-policy-as-code-and-dsl.md) — OpenFGA / AWS Cedar / OPA Rego 同场景范式对比与 GitOps 治理
18. [18. 云原生工作负载身份与零信任实践](docs/18-workload-identity-and-zero-trust.md) — K8s OIDC Federation、CI/CD 无密钥部署、SPIFFE/SPIRE 与双层零信任
19. [19. IAM 威胁建模（STRIDE）与红蓝攻防手册](docs/19-threat-modeling-and-red-team.md) — STRIDE 威胁矩阵、12 类真实漏洞防线与红蓝必测清单
20. [20. IAM 测试体系、安全回归与性能压测指南](docs/20-testing-and-benchmarking.md) — 授权真值矩阵、协议一致性测试套件、登录风暴压测与混沌演练

---

## 二、工程规范、策略样例、Runbook 与检查单

- **工程规范（[`specs/`](specs/README.md)）**
  - [PostgreSQL 核心 DDL](specs/schema/postgresql/001_iam_core.sql)
  - [OpenAPI 3.1 接口契约](specs/openapi/iam-api.yaml)
  - [SCIM 2.0 属性映射与主流 IdP 兼容指南](specs/scim/scim-2.0-mapping.md)
- **策略样例与单测（[`examples/`](examples/README.md)）**
  - OpenFGA：[model.fga](examples/policies/openfga/model.fga) / [tests.yaml](examples/policies/openfga/tests.yaml)
  - AWS Cedar：[policies.cedar](examples/policies/cedar/policies.cedar) / [schema.cedarschema.json](examples/policies/cedar/schema.cedarschema.json)
  - OPA Rego：[authz.rego](examples/policies/opa/authz.rego) / [authz_test.rego](examples/policies/opa/authz_test.rego)
- **运维应急手册（`runbooks/`）**
  - [Runbook 01：JWKS 签名密钥常规轮换与紧急吊销](runbooks/01-jwks-key-rotation.md)
  - [Runbook 02：账号接管（ATO）与凭证泄露应急响应](runbooks/02-incident-account-takeover.md)
  - [Runbook 03：外部 IdP 宕机 / SSO 锁死与 Break-glass 破冰](runbooks/03-idp-outage-and-breakglass.md)
- **评审与验收清单（`checklists/`）**
  - [Checklist 01：企业大客户安全评审（SOC 2 / ISO 27001 / SIG）IAM 自查表](checklists/enterprise-security-review.md)
  - [Checklist 02：新业务服务接入 IAM 评审与上线验收单](checklists/service-onboarding.md)

---

## 三、按角色快速阅读路径

- **产品经理 / 技术负责人（立项、边界与选型）**：`01` → `02` → `09` → `12` → `checklists/enterprise-security-review`
- **后端 / 平台研发（落地与接入）**：`03` → `04` → `07` → `08` → `13` → `15` → `specs/` → `checklists/service-onboarding`
- **AI / 多租户业务架构师**：`04` → `09` → `10` → `17` → `examples/`
- **安全工程师 / SRE（攻防、零信任与应急）**：`06` → `11` → `16` → `18` → `19` → `20` → `runbooks/`
