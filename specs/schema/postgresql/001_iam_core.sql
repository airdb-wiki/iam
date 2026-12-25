-- ============================================================================
-- AirDB IAM Core Schema (PostgreSQL 15+)
-- 覆盖范围：身份目录、凭证隔离、多租户与群组、SSO/SCIM 联邦、RBAC + ReBAC、
--          Refresh Token 家族防重放、不可篡改分区审计日志、RLS 多租户护栏
-- 设计约定：所有主键采用带业务前缀的不可变 ULID / UUIDv7（如 usr_01J...）
-- ============================================================================

BEGIN;

-- ----------------------------------------------------------------------------
-- 1. 身份与登录标识（Identity & Identifiers）
-- ----------------------------------------------------------------------------

CREATE TABLE identities (
    id                 TEXT PRIMARY KEY,
    principal_type     TEXT NOT NULL CHECK (principal_type IN ('human', 'service_account', 'ai_agent')),
    status             TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended', 'deleted')),
    display_name       TEXT,
    avatar_url         TEXT,
    owner_id           TEXT REFERENCES identities(id),
    tokens_valid_after TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    metadata           JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    -- 非人类身份（NHI）必须绑定归属人
    CONSTRAINT chk_nhi_owner CHECK (
        principal_type = 'human' OR owner_id IS NOT NULL
    )
);

CREATE INDEX idx_identities_type_status ON identities (principal_type, status);
CREATE INDEX idx_identities_owner ON identities (owner_id) WHERE owner_id IS NOT NULL;

CREATE TABLE identity_identifiers (
    id               TEXT PRIMARY KEY,
    identity_id      TEXT NOT NULL REFERENCES identities(id),
    provider_id      TEXT NOT NULL DEFAULT 'local', -- 'local' 或 sso_connections.id
    identifier_type  TEXT NOT NULL CHECK (identifier_type IN ('email', 'phone', 'username', 'oidc_sub', 'saml_nameid')),
    identifier_value TEXT NOT NULL,                 -- 写入前由应用层归一化（如 email 小写去首尾空格）
    verified_at      TIMESTAMPTZ,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (provider_id, identifier_type, identifier_value)
);

CREATE INDEX idx_identifiers_identity ON identity_identifiers (identity_id);

-- ----------------------------------------------------------------------------
-- 2. 凭证隔离存储（Credentials）
-- ----------------------------------------------------------------------------

CREATE TABLE credentials (
    id           TEXT PRIMARY KEY,
    identity_id  TEXT NOT NULL REFERENCES identities(id),
    tenant_id    TEXT, -- 仅 API Key / 租户级凭证非空，人类密码/Passkey 为全局 NULL
    cred_type    TEXT NOT NULL CHECK (cred_type IN ('password', 'webauthn', 'totp', 'recovery_code', 'api_key', 'client_secret')),
    label        TEXT,
    key_prefix   TEXT, -- 仅 API Key 存储可展示前缀（如 airdb_live_9f3a）
    secret_hash  TEXT, -- Argon2id 哈希 / SHA-256 摘要 / KMS 信封加密密文（TOTP）
    public_data  JSONB NOT NULL DEFAULT '{}'::jsonb, -- WebAuthn 公钥/sign_count/BE/BS；API Key scopes
    expires_at   TIMESTAMPTZ,
    last_used_at TIMESTAMPTZ,
    revoked_at   TIMESTAMPTZ,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_credentials_identity_active
    ON credentials (identity_id, cred_type)
    WHERE revoked_at IS NULL;

CREATE UNIQUE INDEX idx_credentials_api_key_prefix
    ON credentials (key_prefix)
    WHERE cred_type = 'api_key' AND key_prefix IS NOT NULL;

-- ----------------------------------------------------------------------------
-- 3. 多租户、域名验证、联邦连接与群组（Tenants, Domains, SSO & Groups）
-- ----------------------------------------------------------------------------

CREATE TABLE tenants (
    id              TEXT PRIMARY KEY,
    slug            TEXT NOT NULL UNIQUE,
    name            TEXT NOT NULL,
    status          TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended', 'offboarding', 'deleted')),
    security_policy JSONB NOT NULL DEFAULT '{
        "enforce_sso": false,
        "require_mfa": false,
        "session_idle_timeout_sec": 86400,
        "session_abs_timeout_sec": 604800,
        "ip_allowlist": []
    }'::jsonb,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE tenant_domains (
    id                 TEXT PRIMARY KEY,
    tenant_id          TEXT NOT NULL REFERENCES tenants(id),
    domain             TEXT NOT NULL UNIQUE, -- 小写域名，禁止公共邮箱域
    verification_token TEXT NOT NULL,
    verified_at        TIMESTAMPTZ,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_tenant_domains_tenant ON tenant_domains (tenant_id);

CREATE TABLE sso_connections (
    id                 TEXT PRIMARY KEY,
    tenant_id          TEXT NOT NULL REFERENCES tenants(id),
    protocol           TEXT NOT NULL CHECK (protocol IN ('oidc', 'saml2')),
    name               TEXT NOT NULL,
    status             TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'active', 'disabled')),
    config             JSONB NOT NULL, -- Issuer/EntityID/ACS/公钥证书(支持 primary+secondary)/属性映射
    jit_enabled        BOOLEAN NOT NULL DEFAULT TRUE,
    scim_enabled       BOOLEAN NOT NULL DEFAULT FALSE,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_sso_connections_tenant ON sso_connections (tenant_id, status);

CREATE TABLE memberships (
    id           TEXT PRIMARY KEY,
    tenant_id    TEXT NOT NULL REFERENCES tenants(id),
    identity_id  TEXT NOT NULL REFERENCES identities(id),
    status       TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('invited', 'active', 'suspended', 'removed')),
    external_ref TEXT, -- SCIM 来源 ID
    joined_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, identity_id)
);

CREATE INDEX idx_memberships_identity ON memberships (identity_id, status);
CREATE INDEX idx_memberships_tenant_ext ON memberships (tenant_id, external_ref) WHERE external_ref IS NOT NULL;

CREATE TABLE groups (
    id           TEXT PRIMARY KEY,
    tenant_id    TEXT NOT NULL REFERENCES tenants(id),
    name         TEXT NOT NULL,
    description  TEXT,
    external_ref TEXT, -- SCIM Group ID
    created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, name)
);

CREATE TABLE group_members (
    tenant_id   TEXT NOT NULL REFERENCES tenants(id),
    group_id    TEXT NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
    identity_id TEXT NOT NULL REFERENCES identities(id),
    added_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (tenant_id, group_id, identity_id)
);

CREATE INDEX idx_group_members_identity ON group_members (tenant_id, identity_id);

-- ----------------------------------------------------------------------------
-- 4. 授权域：角色、限时绑定与细粒度关系元组（RBAC + JIT + ReBAC）
-- ----------------------------------------------------------------------------

CREATE TABLE roles (
    id          TEXT PRIMARY KEY,
    tenant_id   TEXT REFERENCES tenants(id), -- NULL 表示平台内置系统角色
    name        TEXT NOT NULL,
    description TEXT,
    permissions TEXT[] NOT NULL DEFAULT '{}',
    is_system   BOOLEAN NOT NULL DEFAULT FALSE,
    version     INT NOT NULL DEFAULT 1,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX idx_roles_system_name ON roles (name) WHERE tenant_id IS NULL;
CREATE UNIQUE INDEX idx_roles_tenant_name ON roles (tenant_id, name) WHERE tenant_id IS NOT NULL;

CREATE TABLE role_bindings (
    id             TEXT PRIMARY KEY,
    tenant_id      TEXT NOT NULL REFERENCES tenants(id),
    subject_type   TEXT NOT NULL CHECK (subject_type IN ('identity', 'group')),
    subject_id     TEXT NOT NULL,
    role_id        TEXT NOT NULL REFERENCES roles(id),
    resource_scope TEXT NOT NULL DEFAULT '*', -- '*' 或 'project:prj_01J...'
    granted_by     TEXT REFERENCES identities(id),
    reason         TEXT,
    expires_at     TIMESTAMPTZ,               -- 非空即 JIT 限时权限
    created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_role_bindings_subject ON role_bindings (tenant_id, subject_type, subject_id);
CREATE INDEX idx_role_bindings_expiry ON role_bindings (expires_at) WHERE expires_at IS NOT NULL;

-- 关系元组表（中小型规模可落 PG；超大规模建议独立部署 OpenFGA / SpiceDB）
CREATE TABLE relation_tuples (
    tenant_id    TEXT NOT NULL REFERENCES tenants(id),
    object_type  TEXT NOT NULL,
    object_id    TEXT NOT NULL,
    relation     TEXT NOT NULL,
    subject_type TEXT NOT NULL,
    subject_id   TEXT NOT NULL,
    subject_rel  TEXT NOT NULL DEFAULT '',
    created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (tenant_id, object_type, object_id, relation, subject_type, subject_id, subject_rel)
);

CREATE INDEX idx_relation_tuples_reverse
    ON relation_tuples (tenant_id, subject_type, subject_id, relation, object_type);

-- ----------------------------------------------------------------------------
-- 5. 会话、OAuth 客户端与 Refresh Token 家族（AuthN Runtime）
-- ----------------------------------------------------------------------------

CREATE TABLE oauth_clients (
    id                      TEXT PRIMARY KEY,
    tenant_id               TEXT REFERENCES tenants(id), -- NULL 表示平台第一方应用
    name                    TEXT NOT NULL,
    client_type             TEXT NOT NULL CHECK (client_type IN ('public', 'confidential')),
    token_endpoint_auth     TEXT NOT NULL CHECK (token_endpoint_auth IN ('none', 'client_secret_basic', 'private_key_jwt', 'tls_client_auth')),
    redirect_uris           TEXT[] NOT NULL DEFAULT '{}',
    allowed_grant_types     TEXT[] NOT NULL DEFAULT '{authorization_code,refresh_token}',
    allowed_scopes          TEXT[] NOT NULL DEFAULT '{openid,profile,email}',
    jwks_uri                TEXT,
    backchannel_logout_uri  TEXT,
    require_pkce            BOOLEAN NOT NULL DEFAULT TRUE,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE refresh_tokens (
    id          TEXT PRIMARY KEY, -- jti
    family_id   TEXT NOT NULL,    -- 同一登录会话派生的令牌家族，用于重用检测整家族吊销
    identity_id TEXT NOT NULL REFERENCES identities(id),
    tenant_id   TEXT REFERENCES tenants(id),
    client_id   TEXT NOT NULL REFERENCES oauth_clients(id),
    token_hash  TEXT NOT NULL UNIQUE, -- SHA-256(refresh_token)，永不存明文
    scopes      TEXT[] NOT NULL DEFAULT '{}',
    dpop_jkt    TEXT,                 -- 启用 DPoP 时的客户端公钥指纹
    used_at     TIMESTAMPTZ,
    revoked_at  TIMESTAMPTZ,
    expires_at  TIMESTAMPTZ NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_refresh_tokens_family ON refresh_tokens (family_id);
CREATE INDEX idx_refresh_tokens_identity ON refresh_tokens (identity_id) WHERE revoked_at IS NULL;

-- ----------------------------------------------------------------------------
-- 6. 不可篡改审计日志（按月分区，应用账号仅授予 INSERT/SELECT 权限）
-- ----------------------------------------------------------------------------

CREATE TABLE audit_logs (
    id              TEXT NOT NULL,
    occurred_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    tenant_id       TEXT,
    actor_id        TEXT NOT NULL,
    actor_type      TEXT NOT NULL CHECK (actor_type IN ('human', 'service_account', 'ai_agent', 'system')),
    impersonator_id TEXT, -- 委派/代操作时的实际发起者
    action          TEXT NOT NULL,
    resource_type   TEXT,
    resource_id     TEXT,
    outcome         TEXT NOT NULL CHECK (outcome IN ('success', 'denied', 'failure')),
    reason_code     TEXT,
    ip_address      INET,
    user_agent      TEXT,
    trace_id        TEXT,
    metadata        JSONB NOT NULL DEFAULT '{}'::jsonb,
    PRIMARY KEY (occurred_at, id)
) PARTITION BY RANGE (occurred_at);

CREATE INDEX idx_audit_logs_tenant_time ON audit_logs (tenant_id, occurred_at DESC);
CREATE INDEX idx_audit_logs_actor_time ON audit_logs (actor_id, occurred_at DESC);
CREATE INDEX idx_audit_logs_trace ON audit_logs (trace_id) WHERE trace_id IS NOT NULL;

-- 示例分区（生产环境通过 pg_partman 或定时任务提前预建未来 3 个月分区）
CREATE TABLE audit_logs_2026_12 PARTITION OF audit_logs
    FOR VALUES FROM ('2026-12-01 00:00:00+00') TO ('2027-01-01 00:00:00+00');

-- ----------------------------------------------------------------------------
-- 7. 多租户行级安全策略（PostgreSQL RLS 防御纵深示例）
-- 应用每次处理租户请求时在事务内执行：SET LOCAL app.current_tenant_id = 'tnt_...';
-- ----------------------------------------------------------------------------

ALTER TABLE memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE groups ENABLE ROW LEVEL SECURITY;
ALTER TABLE group_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE role_bindings ENABLE ROW LEVEL SECURITY;
ALTER TABLE relation_tuples ENABLE ROW LEVEL SECURITY;

CREATE POLICY tenant_isolation_memberships ON memberships
    USING (tenant_id = current_setting('app.current_tenant_id', true));

CREATE POLICY tenant_isolation_groups ON groups
    USING (tenant_id = current_setting('app.current_tenant_id', true));

CREATE POLICY tenant_isolation_group_members ON group_members
    USING (tenant_id = current_setting('app.current_tenant_id', true));

CREATE POLICY tenant_isolation_role_bindings ON role_bindings
    USING (tenant_id = current_setting('app.current_tenant_id', true));

CREATE POLICY tenant_isolation_relation_tuples ON relation_tuples
    USING (tenant_id = current_setting('app.current_tenant_id', true));

COMMIT;
