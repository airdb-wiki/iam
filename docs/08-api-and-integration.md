# 08. API 契约与业务接入指南

良好的 IAM 不仅要内部架构清晰，更要对外提供**标准化、低心智负担的协议与接入契约**，避免各业务服务各自解析 Token、各自写死权限判断。

---

## 一、IAM 对外接口全景

IAM 对外接口按职责划分为 **4 组端点**：

### 1. 标准认证与联邦端点（OAuth 2.0 / OIDC / SAML）
| 路径 | 方法 | 用途 |
| :--- | :--- | :--- |
| `/.well-known/openid-configuration` | `GET` | OIDC 发现文档，暴露端点地址、支持的算法与能力 |
| `/.well-known/jwks.json` | `GET` | 公钥集合（供网关和上游服务本地验签 JWT，支持多 `kid`） |
| `/oauth2/authorize` | `GET` | 授权码流程入口（强制 PKCE + `state` + `nonce`） |
| `/oauth2/token` | `POST` | 令牌签发与刷新（支持 `authorization_code`、`refresh_token`、`client_credentials`、`token-exchange`） |
| `/oauth2/revoke` | `POST` | 主动吊销 Refresh Token / Access Token（RFC 7009） |
| `/oauth2/introspect` | `POST` | 面向 Opaque Token 或高安全场景的在线令牌自省（RFC 7662） |
| `/oauth2/userinfo` | `GET` | 获取当前登录主体的基础身份声明 |
| `/saml/{tenant_slug}/acs` | `POST` | SAML 2.0 断言消费服务端点（作为 SP 接入外部企业 IdP） |

### 2. 数据面鉴权端点（AuthZ / PDP API，建议同时提供 gRPC + REST）

```http
POST /v1/authz/check
Content-Type: application/json

{
  "tenant_id": "tnt_01JABC",
  "principal": {
    "type": "human",
    "id": "usr_01JXYZ",
    "actor": { "type": "ai_agent", "id": "agt_01J999" }
  },
  "action": "document:update",
  "resource": {
    "type": "document",
    "id": "doc_42",
    "attributes": { "classification": "confidential" }
  },
  "context": {
    "ip": "10.20.1.5",
    "mfa_verified": true,
    "consistency_token": "zk_987654"
  }
}
```

典型响应：
```json
{
  "decision": "allow",
  "reason": "matched_policy:pol_doc_editor",
  "decision_id": "dec_01JDEC"
}
```

除单次 `Check` 外，PDP 还应提供另外两个高频原语：
- **`POST /v1/authz/batch-check`**：一次往返批量校验多个 `(action, resource)`，供前端按权限控制按钮显隐或后端批量过滤。
- **`POST /v1/authz/list-objects`**：给定 `(principal, action, resource_type)`，返回有权访问的资源 ID 列表或过滤条件，用于列表页权限下推。

### 3. 目录同步端点（SCIM 2.0）
- `GET/POST /scim/v2/Users`、`GET/PUT/PATCH/DELETE /scim/v2/Users/{id}`
- `GET/POST /scim/v2/Groups`、`GET/PUT/PATCH/DELETE /scim/v2/Groups/{id}`
- 鉴权方式：每个企业租户独立签发 SCIM Bearer Token（可轮换、可吊销、限定租户边界）。

### 4. 控制面管理 API（Control Plane）
- `/v1/tenants/{tid}/members`、`/roles`、`/role-bindings`、`/sso-connections`、`/service-accounts`、`/api-keys`、`/audit-logs`。
- 所有管理面写操作**必须幂等**（支持 `Idempotency-Key`），且强制写入审计日志。

---

## 二、业务接入架构：网关与业务服务的分工

```mermaid
flowchart LR
    Client["Web / Mobile / CLI"] -->|"Cookie 或 Bearer JWT"| GW["API Gateway (PEP-1)\n1. 验签 JWT / 换取内部上下文\n2. 校验基础吊销与租户归属\n3. 注入签名内部 Header"]
    GW -->|"透传内部身份上下文"| Svc["业务微服务 (PEP-2)\n1. 读取内部身份上下文\n2. 加载资源元数据\n3. 调用 PDP 做细粒度 Check"]
    Svc <-->|"gRPC (<5ms)"| PDP["IAM PDP / 本地 Sidecar"]
    GW -.->|"定时拉取"| JWKS["IAM JWKS / 吊销广播"]
```

### 清晰的分工边界
1. **API 网关层（PEP-1）负责“粗粒度入口把关”**：
   - 统一校验 JWT 签名（基于本地缓存的 JWKS）、`exp`/`iss`/`aud` 以及黑名单/吊销水位线。
   - 若面向浏览器（Web SPA），建议由 **BFF（Backend-for-Frontend）** 持有 `HttpOnly` Cookie，在服务端换取短效内部 JWT 后再转发给下游微服务。
   - 向下游服务透传受信任的标准化上下文（建议使用内部短效签名 Token 或受 mTLS 保护的 Header，如 `X-Identity-Id`、`X-Tenant-Id`、`X-Actor-Id`、`X-Scopes`），**严禁直接信任外部客户端伪造的 Header**。
2. **业务服务层（PEP-2）负责“细粒度资源鉴权”**：
   - 网关无法知道 `doc_42` 属于哪个文件夹、谁分享了它；业务服务在查出资源基础属性后，通过统一 IAM SDK 调用 PDP 执行 `Check(principal, action, resource)`。
   - 业务服务同时负责领域状态校验（例如“文档已锁定不可编辑”）。

---

## 三、JWT Claim 最小化规范

Access Token 应保持精简（建议 < 1 KB），仅承载身份与粗粒度上下文：

```json
{
  "iss": "https://iam.example.com",
  "sub": "usr_01JXYZ",
  "aud": ["https://api.example.com"],
  "tid": "tnt_01JABC",
  "jti": "tok_01JTOK",
  "iat": 1766664000,
  "exp": 1766664900,
  "amr": ["pwd", "hwk"],
  "scp": ["projects:read", "docs:write"],
  "act": {
    "sub": "agt_01J999"
  }
}
```

- **不要放进 JWT 的内容**：全量细粒度权限列表、邮箱/手机号等敏感 PII、经常变化的角色详情。
- **`act`（Actor Claim，RFC 8693）**：当服务或 AI Agent 代表用户操作时，通过 `act` 显式标识实际执行者，便于下游鉴权与审计。

---

## 四、业务接入上线检查清单

- [ ] 是否移除了业务自带的登录校验与裸解析密码逻辑？
- [ ] JWT 验签是否校验了 `iss`、`aud`、`exp` 并限定签名算法白名单（拒绝 `none` 与算法混淆）？
- [ ] 所有涉及资源 ID 的接口是否都经过服务端租户归属校验与 PDP `Check`？
- [ ] 列表接口是否实现了权限下推（避免先查全量再内存过滤导致分页错乱与性能问题）？
- [ ] 错误响应是否严格区分 `401 Unauthorized`（未认证/令牌失效）与 `403 Forbidden`（已认证但无权限）？对跨租户探测的敏感资源必要时返回 `404` 防止资源存在性枚举。
