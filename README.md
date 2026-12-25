# IAM（Identity and Access Management）文档库

本仓库整理 **IAM（身份与访问管理，Identity and Access Management）** 的核心知识体系、系统边界（Scope）、关键问题与工程架构设计参考，适用于平台研发、安全架构师以及需要规划或落地 IAM 体系的团队。

## 什么是 IAM？

一句话概括：**确保「正确的身份（Who）」，在「正确的上下文（Context）」下，以「最小必要权限（What）」，访问「正确的资源（Resource）」，并且全过程「可审计、可追溯（Audit）」。**

业界通常用 **4A 模型** 概括 IAM 的核心职责：

| 维度 | 英文 | 核心问题 |
| :--- | :--- | :--- |
| **账号管理** | **Account** | 谁存在？身份从哪来、如何变更、何时注销？ |
| **身份认证** | **Authentication (AuthN)** | 你如何证明「你是你」？ |
| **访问授权** | **Authorization (AuthZ)** | 你被允许对哪些资源执行什么操作？ |
| **安全审计** | **Audit** | 谁在什么时候、从哪里、对什么做了什么、结果如何？ |

---

## 文档目录

1. [01. IAM 的边界（Scope）与核心问题](docs/01-scope-and-problems.md)
   - IAM 负责什么（In Scope）与不负责什么（Out of Scope）
   - IAM 需要解决的 8 类核心问题
   - 四大典型业务场景：B2E / B2B / B2C / NHI（机器与 AI Agent 身份）
2. [02. 核心概念与系统架构](docs/02-architecture-and-concepts.md)
   - 4A 模型与核心领域实体（Principal、Tenant、Credential、Policy 等）
   - IAM 分层架构与实体关系图
   - 控制面（Control Plane）与数据面（Data Plane）划分
3. [03. 身份认证体系（AuthN）](docs/03-authentication.md)
   - 认证方式演进：密码、MFA、Passkey / WebAuthn
   - 会话与令牌：Session vs JWT、刷新与吊销策略
   - 标准协议选型：OAuth 2.0、OIDC、SAML 2.0、LDAP
4. [04. 访问授权体系（AuthZ）](docs/04-authorization.md)
   - 权限模型演进与选型：ACL、RBAC、ABAC、ReBAC、PBAC
   - 策略执行架构（PEP / PDP / PIP / PAP）
   - 多租户隔离与资源层级授权设计
5. [05. 身份全生命周期与联邦](docs/05-identity-lifecycle.md)
   - JML（入职-调岗-离职）自动化与账号治理
   - 身份联邦（SSO / IdP / SP）与自动置备（SCIM 2.0 / JIT）
   - 非人类身份（NHI）：服务账号、Workload Identity 与 API Key 治理
6. [06. 安全治理、风控与合规](docs/06-security-and-governance.md)
   - 不可篡改审计日志与可观测性
   - 特权访问管理（PAM）、JIT 提权与应急通道（Break-glass）
   - 常见攻击面防护与合规框架（SOC 2 / ISO 27001 / GDPR / 等保 2.0）

---

## 快速导航：按角色阅读

- **想先理清边界与立项范围（PM / 架构师）**：优先阅读 [01. IAM 的边界与核心问题](docs/01-scope-and-problems.md) 与 [02. 核心概念与系统架构](docs/02-architecture-and-concepts.md)。
- **想落地登录与协议对接（后端 / 安全研发）**：阅读 [03. 身份认证体系](docs/03-authentication.md) 与 [05. 身份全生命周期与联邦](docs/05-identity-lifecycle.md)。
- **想设计多租户权限系统（业务架构 / 平台研发）**：阅读 [04. 访问授权体系](docs/04-authorization.md)。
- **关注安全基线与审计合规（安全 / 合规团队）**：阅读 [06. 安全治理、风控与合规](docs/06-security-and-governance.md)。
