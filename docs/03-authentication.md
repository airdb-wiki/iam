# 03. 身份认证体系（AuthN）

身份认证（Authentication）的核心是验证主体的真实身份，并颁发可信赖的短期会话或令牌，同时在**安全性**与**用户体验**之间取得平衡。

---

## 一、认证因子与演进趋势

认证因子通常分为三类：
- **所知（Something you know）**：密码、PIN 码。
- **所有（Something you have）**：手机设备、硬件安全密钥（YubiKey）、TOTP 令牌、mTLS 客户端证书。
- **固有（Something you are）**：指纹、人脸等生物特征（现代实践通常通过设备本地安全芯片 + WebAuthn 绑定，不向服务端上传生物特征原数据）。

### 主流认证方式安全与体验对比

| 认证方式 | 抗钓鱼能力 | 典型风险 | 推荐定位 |
| :--- | :--- | :--- | :--- |
| **密码（Password）** | 弱 | 撞库、弱口令、钓鱼、复用 | 必须配合 Argon2id/scrypt 加盐哈希存储 + 限流 + MFA；逐步降级为兜底方式 |
| **短信 / 邮件 OTP** | 弱 | SIM 卡劫持、中间人钓鱼、通道延迟 | 适合 B2C 快捷登录与低风险找回，**不建议作为特权账号唯一 MFA** |
| **TOTP（Authenticator App）** | 中 | 实时反向代理钓鱼（AiTM） | 企业标准 MFA 基线，离线可用 |
| **Passkey / WebAuthn（FIDO2）** | **强（域名绑定）** | 设备丢失需配多设备/恢复码 | **现代首选**，同时满足无密码体验与抗钓鱼最高安全等级 |
| **mTLS / 密钥对签名** | 强 | 私钥管理与证书轮换复杂度 | 服务间通信、零信任设备认证、高安全 API |

### 自适应认证与 Step-Up Auth
- **自适应认证（Risk-based Auth）**：综合设备指纹、IP 信誉、地理位置跳变、不可能旅行（Impossible Travel）计算风险分；低风险放行，中风险触发 MFA，高风险直接阻断。
- **分级升权认证（Step-Up Auth）**：用户常规浏览只需普通登录态；执行敏感操作（修改绑定邮箱、导出数据、删除租户、管理 API Key）时，强制要求在最近 N 分钟内完成过强认证（对应 OIDC 的 `acr` / `amr` / `max_age`）。

---

## 二、会话与令牌设计（Session vs Token）

### 1. 服务端会话（Opaque Session）vs 无状态令牌（JWT）

| 维度 | Opaque Session（Cookie / Reference Token） | JWT（Self-Contained Access Token） |
| :--- | :--- | :--- |
| **校验方式** | 查 Redis / Session Store | 本地验签（JWKS 公钥），无外部 IO |
| **即时吊销** | **极佳**（删缓存即刻生效） | **较弱**（到期前天然有效，需靠短 TTL 或吊销列表弥补） |
| **信息暴露** | 客户端不可见内部声明 | Payload 仅 Base64 编码，**不可放敏感数据** |
| **适用场景** | 浏览器 Web 应用（BFF 模式）、强即时吊销需求 | 微服务间传递上下文、API 网关高并发无状态验签 |

### 2. 推荐的混合最佳实践（Web + API）
- **浏览器端优先采用 BFF + HttpOnly Cookie**：避免在 `localStorage` 中直接暴露长期 Access Token 或 Refresh Token（降低 XSS 窃取风险），配合 `Secure`、`SameSite=Lax/Strict` 与 CSRF 防护。
- **短效 Access Token + Refresh Token 轮换（Rotation）**：
  - Access Token 有效期控制在 **5~15 分钟**，签发方使用非对称算法（`EdDSA` / `ES256` / `RS256`）并通过 `/.well-known/jwks.json` 暴露公钥，支持平滑密钥轮换（`kid`）。
  - Refresh Token 必须服务端落库且启用 **Rotation + Reuse Detection**：每次刷新颁发新 Refresh Token 并作废旧的；一旦检测到已被作废的 Refresh Token 再次使用，立即判定令牌泄露并**吊销整个令牌家族（Token Family）**。
- **即时吊销机制**：虽然 Access Token 短效，但遇到离职、密码重置、账号封禁、手动踢下线等场景，仍需通过“黑名单（`jti`）+ 用户级失效时间戳（`tokens_valid_after`）”实现秒级阻断。

---

## 三、标准认证与授权协议选型

```mermaid
sequenceDiagram
    actor User as 用户浏览器
    participant App as 应用 (RP / Client)
    participant IdP as IAM / IdP

    User->>App: 1. 访问受保护资源
    App->>User: 2. 重定向至 /authorize (含 PKCE code_challenge, state, nonce)
    User->>IdP: 3. 完成登录与 MFA
    IdP->>User: 4. 302 回调应用 (返回一次性 code)
    User->>App: 5. 携带 code 回调
    App->>IdP: 6. 后端通道 /token (code + code_verifier + client_auth)
    IdP-->>App: 7. 返回 ID Token + Access Token + Refresh Token
    App->>App: 8. 校验 ID Token 签名、iss、aud、exp、nonce
    App-->>User: 9. 建立应用会话，进入业务页面
```

### 协议选型对照表

| 协议 | 核心定位 | 典型适用场景 | 关键安全注意事项 |
| :--- | :--- | :--- | :--- |
| **OAuth 2.0** | **委派授权框架**（不是认证协议） | 第三方应用访问 API、服务间调用（Client Credentials） | 现代应用统一使用 **Authorization Code + PKCE**；**严禁使用 Implicit 与 ROPC（密码模式）** |
| **OIDC（OpenID Connect）** | 基于 OAuth 2.0 的现代**身份认证层** | 新建 Web / Mobile / SPA / B2B SaaS 的首选 SSO 协议 | 严格校验 ID Token 的 `iss`、`aud`、`exp`、`nonce` 及签名算法白名单 |
| **SAML 2.0** | 基于 XML 的企业级联邦 SSO 协议 | 对接传统大企业 IdP（Okta、Entra ID、ADFS 等） | 严格防范 XML 签名包装攻击（XSW）、XXE，仅信任预注册的 IdP 元数据与证书 |
| **LDAP / LDAPS** | 目录查询与传统认证协议 | 内网遗留系统、VPN、Git/Wiki 早期企业目录对接 | 必须启用 LDAPS/StartTLS，新系统尽量通过 IdP 桥接而非业务直连 AD/LDAP |

---

## 四、认证安全基线清单

1. **密码策略**：遵循 NIST SP 800-63B 思路——重长度（≥ 12 位）与常见泄露密码黑名单检测，减少无意义的强制定期改密；存储使用 Argon2id。
2. **防枚举与防爆破**：登录、找回密码接口统一错误提示（避免暴露账号是否存在），按 IP + 账号维度实施速率限制与渐进退避。
3. **重放与劫持防护**：OAuth/OIDC 强制使用 `state`（防 CSRF）、`nonce`（防重放）、`PKCE`（防授权码截获）及严格精确匹配的 `redirect_uri` 白名单。
4. **登出完整性**：区分单设备登出、全局所有设备登出以及联邦单点登出（OIDC Back-Channel / Front-Channel Logout）。

---

## 延伸阅读

- [15. OAuth 2.0 / 2.1 与 OIDC 协议深度拆解](15-oauth2-oidc-deep-dive.md)（PAR / DPoP / Device Flow / Mix-Up 防护）
- [16. Passkey / WebAuthn 与现代 MFA 工程实践](16-passkeys-and-mfa-engineering.md)（Synced vs Device-Bound Passkey、账号恢复与自适应风控）
- [Runbook 01：JWKS 签名密钥常规轮换与紧急吊销](../runbooks/01-jwks-key-rotation.md)
