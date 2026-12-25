# 15. OAuth 2.0 / 2.1 与 OIDC 协议深度拆解

很多安全漏洞并非源于密码学被攻破，而是源于对 OAuth 2.0 / OIDC 协议细节理解偏差。本文结合现代安全最佳实践（**RFC 9700** 与 **OAuth 2.1**），深度拆解核心授权流、高级安全扩展、客户端认证方式与常见实现陷阱。

---

## 一、OAuth 2.1 核心收紧项（与传统 OAuth 2.0 的关键差异）

如果你今天从零实现或配置 OAuth 2.0，请直接以 **OAuth 2.1 / RFC 9700** 作为基线：

| 变更点 | 传统 OAuth 2.0 | 现代 OAuth 2.1 / RFC 9700 要求 |
| :--- | :--- | :--- |
| **PKCE（RFC 7636）** | 仅建议移动原生端使用 | **所有客户端强制启用**（包括 Confidential Client），且仅允许 `S256`，禁用 `plain` |
| **Implicit Grant (`response_type=token`)** | 早期 SPA 常用 | **彻底废弃**：Access Token 暴露在浏览器历史、Referer 与脚本中 |
| **ROPC（密码模式 `grant_type=password`）** | 早期第一方 App 常用 | **彻底废弃**：绕过 MFA/SSO，扩大密码泄露面 |
| **Redirect URI 匹配** | 允许部分前缀/通配符匹配 | **严格精确字符串匹配**（除本机回环端口 `127.0.0.1` 特殊规则外） |
| **Refresh Token 安全** | 长期静态持有 | 公共客户端必须采用 **Sender-Constrained（如 DPoP/mTLS）** 或 **Rotation + Reuse Detection** |
| **URL Query 传 Token** | 曾允许 `?access_token=...` | **彻底禁止**：必须通过 `Authorization: Bearer` 或 DPoP Header 传递 |

---

## 二、典型授权流选型与交互细节

### 1. Authorization Code + PKCE（Web / SPA / Mobile / Desktop 首选）
- 客户端生成高熵随机字符串 `code_verifier`（43~128 字符），计算 `code_challenge = BASE64URL(SHA256(code_verifier))`。
- `/oauth2/authorize` 携带 `code_challenge`、`code_challenge_method=S256`、`state`（防 CSRF）和 `nonce`（OIDC 防重放）。
- `/oauth2/token` 兑换 `code` 时提交 `code_verifier`；授权服务器重新计算哈希并比对，同时将 `code` 置为**一次性已消费**（若同一 `code` 被二次提交，**立即吊销之前由此 `code` 签发的所有 Token**）。

### 2. Device Authorization Grant（RFC 8628，CLI / TV / 无浏览器终端）

```mermaid
sequenceDiagram
    participant CLI as CLI / IoT 终端
    participant IAM as IAM Server
    actor User as 用户（手机/PC 浏览器）

    CLI->>IAM: 1. POST /oauth2/device_authorization (client_id, scope)
    IAM-->>CLI: 2. 返回 device_code, user_code (如 WDJB-MJHT), verification_uri, interval
    CLI-->>User: 3. 终端打印链接与 user_code（或二维码）
    User->>IAM: 4. 浏览器打开链接、完成 SSO/MFA 并确认授权 user_code
    loop 按 interval 轮询（遵循 slow_down 退避）
        CLI->>IAM: 5. POST /oauth2/token (grant_type=device_code)
    end
    IAM-->>CLI: 6. 返回 Access Token + Refresh Token
```

- **安全要点**：`user_code` 有效期控制在 5~10 分钟；确认页面必须清晰展示客户端名称、来源 IP/地理位置与请求的 Scope，防范“设备码钓鱼（Device Code Phishing）”。

### 3. Client Credentials（服务间 M2M）
- 无终端人类用户参与，直接以客户端身份换取短效 Access Token。
- 生产环境建议优先使用 **`private_key_jwt`** 或 **`mTLS`**，而非长期静态 `client_secret`。

---

## 三、客户端认证方式安全分级（Token Endpoint Auth）

| 方式 | 机制 | 安全等级 | 适用场景 |
| :--- | :--- | :--- | :--- |
| `none` + PKCE | 无客户端密钥，仅靠 PKCE 保护授权码 | 基础（仅限公共客户端） | SPA、原生 Mobile App、开源 CLI |
| `client_secret_basic` / `post` | 发送共享静态密钥 | 中（需防日志泄露与定期轮换） | 传统后端 Web 应用 |
| `private_key_jwt`（RFC 7523） | 客户端用私钥签发一次性短效 JWT 断言（含 `jti`/`exp`/`aud`），服务端用预注册 JWKS 验签 | **高（私钥永不离开客户端）** | 高安全 B2B 集成、金融/开放平台 API |
| `tls_client_auth`（mTLS, RFC 8705） | 传输层双向证书认证 + 可选证书绑定 Token（`cnf.x5t#S256`） | **极高（Sender-Constrained）** | Open Banking、内网零信任微服务 |

---

## 四、高阶安全扩展：PAR 与 DPoP

### 1. PAR（Pushed Authorization Requests, RFC 9126）
- **解决什么问题**：传统 `/authorize` 把 `scope`、`redirect_uri`、`state` 暴露在浏览器 URL 参数中，容易被用户端或中间链路篡改/截断。
- **机制**：后端客户端先通过认证通道 `POST /oauth2/par` 提交所有授权参数，换取一次性短效句柄 `request_uri`（如 `urn:ietf:params:oauth:request_uri:6esc...`），随后浏览器重定向只带 `client_id` 和 `request_uri`。

### 2. DPoP（Demonstrating Proof-of-Possession, RFC 9449）
- **解决什么问题**：普通 Bearer Token 是“谁拿到谁就能用”（一旦被 XSS、日志或代理窃取，攻击者可在任意机器重放）。
- **机制**：
  1. 客户端在本地生成非对称密钥对（浏览器可用 WebCrypto 不可导出私钥存储在 IndexedDB）。
  2. 请求 `/token` 与业务 API 时，在 `DPoP` 请求头中附带一个由该私钥签名的短效证明 JWT（绑定 HTTP 方法 `htm`、目标 URI `htu`、时间戳 `iat`、一次性 `jti` 及 Access Token 哈希 `ath`）。
  3. 签发的 Access Token 内嵌公钥指纹 `cnf.jkt`；资源服务器校验 DPoP 证明签名与 `cnf.jkt` 一致后才放行。即使 Token 泄露，攻击者没有私钥也无法异地重用。

---

## 五、单点登出（OIDC Single Logout）机制对比

| 机制 | 触发路径 | 优点 | 缺点 |
| :--- | :--- | :--- | :--- |
| **Front-Channel Logout** | IdP 登出页渲染多个隐藏 `<iframe>` 触发各 RP 登出端点 | 适合仅依赖浏览器 Cookie 的轻量应用 | 受第三方 Cookie 拦截（ITP/SameSite）影响，不可靠 |
| **Back-Channel Logout** | IdP 后端直接向各 RP 注册的回调地址 POST 签名 `logout_token` | **可靠、不依赖浏览器状态**，适合企业级即时清退 | RP 需维护服务端 Session 或 `sid` 黑名单，且端点需公网/内网可达 |

> **工程建议**：关键企业应用统一以 **Back-Channel Logout + 短效 Access Token（5~15 分钟）** 作为主方案。

---

## 六、OAuth / OIDC 高频实现陷阱清单

1. **Mix-Up 攻击**：同一应用接入多个外部 IdP 时，若所有 IdP 共用同一个 `redirect_uri` 且不校验 `iss`，攻击者可能将良性 IdP 的授权码诱导发送给恶意 IdP。**解法**：为每个 IdP 使用独立 `redirect_uri`（如 `/callback/{provider_id}`）或校验 RFC 9207 的 `iss` 回调参数。
2. **用 Access Token 做身份认证**：业务端直接把第三方颁发的 Access Token 当作“已登录证明”，容易引发 **Token Substitution（混淆代理替换）**。**解法**：登录态认证必须校验 **ID Token**（含 `aud == client_id`、`iss`、`nonce`）。
3. **开放重定向链（Open Redirect）**：虽然 `redirect_uri` 精确匹配，但如果 `redirect_uri` 指向了应用内一个支持任意 `?next=https://evil.com` 的跳转页，授权码仍会经由 Referer 或跳转泄露。
4. **遗漏 `aud` 校验**：API 服务只验证 JWT 签名有效却不验证 `aud` 是否包含自身服务标识，导致面向服务 A 签发的 Token 被跨界拿去调用服务 B。
