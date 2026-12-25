# 07. 数据模型与存储设计（Data Model & Schema）

IAM 的数据模型一旦上线极难推倒重来。本文在 [02. 核心概念与系统架构](02-architecture-and-concepts.md) 的概念模型基础上，给出一套可直接用于多租户生产系统的关系型存储 Schema 参考与关键工程约束。

---

## 一、核心设计约束

1. **不可变主键（Immutable ID）**：所有实体使用不可变内部主键（推荐带前缀的 ULID / UUIDv7，如 `usr_01J...`、`tnt_01J...`、`sa_01J...`），兼具全局唯一、时间有序（索引友好）和日志可读性。**严禁用邮箱或手机号作为外键**。
2. **身份与登录标识解耦**：将 `identities`（主体）与 `identity_identifiers`（邮箱、手机号、外部 IdP `sub`）拆分，支持一个用户绑定多种登录方式及平滑换绑。
3. **全局用户与租户成员分离**：`identities` 全局唯一，`memberships` 表达“某身份在某租户内的状态与角色”。同一自然人可加入多个租户，彼此状态互不干扰。
4. **凭证独立隔离存储**：密码哈希、Passkey 公钥、TOTP 密钥（需信封加密）独立存放在 `credentials` 表，严禁与基础 Profile 混表，降低误查/误日志泄露风险。
5. **逻辑停用与合规匿名化**：用户离职或注销时不应物理删除主键，避免历史 `audit_logs` 断链；GDPR 删除请求可通过清除 PII 字段并写入不可逆匿名占位符满足。

---

## 二、核心表结构参考（PostgreSQL 风格）

### 1. 身份与凭证域

```sql
-- 全局主体表（人类用户 / 服务账号 / AI Agent 统一抽象）
CREATE TABLE identities (
    id              TEXT PRIMARY KEY,              -- usr_... / sa_... / agt_...
    principal_type  TEXT NOT NULL,                 -- 'human' | 'service_account' | 'ai_agent'
    status          TEXT NOT NULL DEFAULT 'active',-- 'active' | 'suspended' | 'deleted'
    display_name    TEXT,
    owner_id        TEXT REFERENCES identities(id),-- NHI 必须绑定人类/团队 Owner
    tokens_valid_after TIMESTAMPTZ NOT NULL DEFAULT NOW(), -- 全局吊销水位线
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 登录标识表（支持邮箱、手机号、外部联邦账号）
CREATE TABLE identity_identifiers (
    id              TEXT PRIMARY KEY,
    identity_id     TEXT NOT NULL REFERENCES identities(id),
    identifier_type TEXT NOT NULL,                 -- 'email' | 'phone' | 'oidc_sub' | 'saml_nameid'
    provider_id     TEXT NOT NULL DEFAULT 'local', -- 'local' 或外部 IdP 配置 ID
    identifier_value TEXT NOT NULL,                -- 归一化存储（如邮箱小写去空格）
    verified_at     TIMESTAMPTZ,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (provider_id, identifier_type, identifier_value)
);
CREATE INDEX idx_identifiers_identity ON identity_identifiers (identity_id);

-- 认证凭证表（敏感信息隔离，密文使用 KMS 信封加密）
CREATE TABLE credentials (
    id              TEXT PRIMARY KEY,
    identity_id     TEXT NOT NULL REFERENCES identities(id),
    cred_type       TEXT NOT NULL,                 -- 'password' | 'webauthn' | 'totp' | 'api_key' | 'client_secret'
    secret_hash     TEXT,                          -- Argon2id 哈希或密钥摘要（API Key 仅存前缀+哈希）
    public_data     JSONB,                         -- WebAuthn 公钥/sign_count、API Key 前缀与 scopes
    expires_at      TIMESTAMPTZ,
    last_used_at    TIMESTAMPTZ,
    revoked_at      TIMESTAMPTZ,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_credentials_identity_active ON credentials (identity_id, cred_type) WHERE revoked_at IS NULL;
```

### 2. 多租户与组织域

```sql
-- 租户表
CREATE TABLE tenants (
    id              TEXT PRIMARY KEY,              -- tnt_...
    slug            TEXT NOT NULL UNIQUE,
    name            TEXT NOT NULL,
    status          TEXT NOT NULL DEFAULT 'active',
    security_policy JSONB NOT NULL DEFAULT '{}',   -- enforce_sso, require_mfa, session_ttl 等
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 租户成员关系表
CREATE TABLE memberships (
    id              TEXT PRIMARY KEY,
    tenant_id       TEXT NOT NULL REFERENCES tenants(id),
    identity_id     TEXT NOT NULL REFERENCES identities(id),
    status          TEXT NOT NULL DEFAULT 'active',-- 'invited' | 'active' | 'suspended'
    external_ref    TEXT,                          -- SCIM 同步来源 ID
    joined_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, identity_id)
);
CREATE INDEX idx_memberships_identity ON memberships (identity_id);
```

### 3. 授权与策略域（RBAC + ReBAC 混合示例）

```sql
-- 角色定义表（tenant_id 为 NULL 表示平台预置系统角色）
CREATE TABLE roles (
    id              TEXT PRIMARY KEY,
    tenant_id       TEXT REFERENCES tenants(id),
    name            TEXT NOT NULL,
    permissions     TEXT[] NOT NULL,               -- 如 ['project:read', 'doc:write']
    is_system       BOOLEAN NOT NULL DEFAULT FALSE,
    version         INT NOT NULL DEFAULT 1,
    UNIQUE (tenant_id, name)
);

-- 角色绑定表（支持限时绑定，满足 JIT 临时提权）
CREATE TABLE role_bindings (
    id              TEXT PRIMARY KEY,
    tenant_id       TEXT NOT NULL REFERENCES tenants(id),
    subject_type    TEXT NOT NULL,                 -- 'identity' | 'group'
    subject_id      TEXT NOT NULL,
    role_id         TEXT NOT NULL REFERENCES roles(id),
    resource_scope  TEXT NOT NULL DEFAULT '*',     -- 如 'project:prj_123' 或 '*'
    expires_at      TIMESTAMPTZ,                   -- 非空即表示临时授权
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_role_bindings_lookup ON role_bindings (tenant_id, subject_type, subject_id);

-- 细粒度关系元组表（ReBAC / Zanzibar 风格，可独立部署于 OpenFGA/SpiceDB）
CREATE TABLE relation_tuples (
    tenant_id       TEXT NOT NULL,
    object_type     TEXT NOT NULL,                 -- 'document' | 'folder' | 'project'
    object_id       TEXT NOT NULL,
    relation        TEXT NOT NULL,                 -- 'owner' | 'editor' | 'viewer' | 'parent'
    subject_type    TEXT NOT NULL,                 -- 'identity' | 'group' | 'folder'
    subject_id      TEXT NOT NULL,
    subject_rel     TEXT NOT NULL DEFAULT '',      -- 例如 group#member 中的 'member'
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (tenant_id, object_type, object_id, relation, subject_type, subject_id, subject_rel)
);
```

### 4. 会话、令牌与审计域

```sql
-- Refresh Token 家族表（支持 Rotation 与重用检测）
CREATE TABLE refresh_tokens (
    id              TEXT PRIMARY KEY,              -- jti
    family_id       TEXT NOT NULL,                 -- 同一次登录派生的令牌家族 ID
    identity_id     TEXT NOT NULL REFERENCES identities(id),
    tenant_id       TEXT,
    client_id       TEXT NOT NULL,
    token_hash      TEXT NOT NULL UNIQUE,          -- SHA-256 摘要，绝不存明文
    used_at         TIMESTAMPTZ,                   -- 已被轮换消耗的时间
    revoked_at      TIMESTAMPTZ,                   -- 吊销时间（检测到重用时按 family_id 批量吊销）
    expires_at      TIMESTAMPTZ NOT NULL,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_refresh_family ON refresh_tokens (family_id);

-- 审计日志表（按月分区 + 应用账号仅授予 INSERT/SELECT 权限，禁止 UPDATE/DELETE）
CREATE TABLE audit_logs (
    id              TEXT NOT NULL,
    occurred_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    tenant_id       TEXT,
    actor_id        TEXT NOT NULL,
    actor_type      TEXT NOT NULL,
    impersonator_id TEXT,                          -- 委派/代操作时的实际发起者
    action          TEXT NOT NULL,                 -- 如 'iam.role.assign'
    resource_type   TEXT,
    resource_id     TEXT,
    outcome         TEXT NOT NULL,                 -- 'success' | 'denied' | 'failure'
    reason_code     TEXT,
    ip_address      INET,
    trace_id        TEXT,
    metadata        JSONB NOT NULL DEFAULT '{}',
    PRIMARY KEY (occurred_at, id)
) PARTITION BY RANGE (occurred_at);
```

---

## 三、存储选型与数据隔离策略

| 数据类别 | 推荐存储引擎 | 核心考量 |
| :--- | :--- | :--- |
| **身份目录 / 租户 / 角色策略** | PostgreSQL（强一致主从 + 只读副本） | ACID 事务、外键约束、唯一性校验与 RLS 行级安全支持 |
| **Session / 黑名单 / 限流计数 / JWKS 缓存** | Redis Cluster（带持久化与多副本） | 亚毫秒读写、TTL 自动过期、支持秒级广播失效 |
| **大规模 ReBAC 关系图** | 专用图授权引擎（SpiceDB / OpenFGA） | 避免在业务 DB 中做深层递归 SQL 查询，提供 Zookie 一致性令牌 |
| **审计日志（冷热分层）** | 热数据 ClickHouse / OpenSearch + 冷数据 S3 WORM（Object Lock） | 高写入吞吐、全文/多维检索、满足合规 1~7 年不可篡改归档 |

### 多租户存储隔离级别选择
- **共享库共享表（Pool Model + `tenant_id`）**：成本最低、运维最简；强烈建议在 PostgreSQL 开启 **RLS（Row-Level Security）** 作为数据库层最后一道防线，防止应用层漏写 `WHERE tenant_id = ?`。
- **混合隔离（Bridge / Silo Model）**：针对金融、政务等强合规大客户，可在数据面路由层支持将特定 `tenant_id` 映射到独立 Schema 或独立数据库实例，同时保持身份网关逻辑不变。
