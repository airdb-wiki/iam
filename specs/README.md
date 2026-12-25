# IAM 工程规范与契约（Specs）

本目录存放可直接用于架构评审、代码生成与数据库初始化的 IAM 参考规范：

- [PostgreSQL 核心表 DDL](schema/postgresql/001_iam_core.sql) — 涵盖身份、登录标识、凭证隔离、多租户、组织群组、RBAC/ReBAC 授权、Refresh Token 家族、SSO 连接与按月分区审计日志，内置 RLS 行级安全参考策略。
- [OpenAPI 3.1 接口契约](openapi/iam-api.yaml) — 涵盖标准 OIDC/OAuth 2.0 端点、PDP 数据面鉴权端点（`check` / `batch-check` / `list-objects`）以及控制面租户、成员、角色、API Key 与审计查询接口。
- [SCIM 2.0 属性映射与主流 IdP 兼容指南](scim/scim-2.0-mapping.md) — 梳理 Okta、Microsoft Entra ID、飞书等企业 IdP 对接 SCIM 2.0 时的常见协议差异与避坑方案。
