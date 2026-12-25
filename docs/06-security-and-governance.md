# 06. 安全治理、风控与合规

IAM 既是安全防线的第一道门，也是攻击者最优先攻击的高价值目标（Tier-0 资产）。除了认证与授权本身，完善的**审计、特权管控、纵深防御与合规能力**是 IAM 走向生产成熟的关键。

---

## 一、审计日志与可观测性（Audit & Observability）

### 1. 必须记录的关键事件类别
- **认证事件**：登录成功/失败、MFA 校验成功/失败、密码重置、会话创建与强制吊销、联邦断言验签失败。
- **身份生命周期事件**：用户创建/修改/停用、SCIM 同步、租户成员加入与移出。
- **授权与策略变更**：角色增删改、权限绑定/解绑、策略变更、外部 IdP 配置变更、高危操作鉴权拒绝。
- **凭证与特权事件**：API Key / Service Account 创建与吊销、JIT 提权申请/审批/生效、Break-glass 应急账号启用。

### 2. 审计日志核心字段规范（5W1H）
每条审计事件应具备结构化、可关联的字段：
- **Who**：`actor_id`、`actor_type`（human / service / agent）、`impersonator_id`（如果是代操作/委派）。
- **When**：精确到毫秒的 UTC 时间戳（服务端生成，不可信客户端时间）。
- **Where**：客户端 IP、地理位置、User-Agent、设备 ID、`tenant_id`。
- **What**：标准动作码（如 `iam.role.assign`）、目标资源类型与 `resource_id`、变更前后 Diff（脱敏后）。
- **Result**：`success` / `denied` / `failure` 及具体原因码。
- **Trace**：全局 `request_id` / `trace_id`，便于串联网关与业务日志。

### 3. 审计日志安全要求
- **只追加、不可篡改（Append-Only / WORM）**：业务系统与普通管理员无权修改或删除历史审计日志。
- **严禁记录敏感机密**：密码、Token、Session ID、私钥、完整 OTP 绝不能落入日志（如需关联可使用单向哈希前缀或 `jti`）。
- **实时流式对接 SIEM**：支持 Webhook / OpenTelemetry / Kafka 导出至企业安全运营平台。

---

## 二、特权访问管理（PAM）与应急通道

普通账号的泄露往往影响局部，而超级管理员账号泄露意味着全盘沦陷。对特权身份应遵循 **零常驻特权（Zero Standing Privileges, ZSP）** 原则：

1. **JIT 临时提权（Just-In-Time Elevation）**：
   - 运维和平台管理员日常仅拥有只读权限；需要排查或变更生产问题时，发起有时限（如 1~4 小时）的提权申请，经审批后自动授予临时角色，到期自动回收。
2. **应急破冰账号（Break-glass Account）**：
   - 用于处理“主 IdP 宕机、SSO 配置写错导致全员无法登录”等极端故障。
   - 特征：独立于外部 SSO 存在、凭证离线拆分托管（如物理保险箱/多人分片密钥）、**一旦登录即刻触发最高级别安全告警**并强制事后复盘与重置凭证。
3. **职责分离（SoD, Separation of Duties）**：
   - 防止单一身份同时拥有互斥高危权限（例如：不能既能发起资金/权限变更，又能自行审批；研发不能直接绕过 CI/CD 修改生产审计日志配置）。

---

## 三、常见攻击面与纵深防御清单

| 攻击类型 | 攻击原理 | 核心防护手段 |
| :--- | :--- | :--- |
| **撞库与暴力破解** | 利用泄露库批量尝试用户名密码 | 速率限制、泄露密码库校验、MFA、Passkey、风控识别异常 IP/ASN |
| **钓鱼与会话劫持（AiTM）** | 伪造登录页截获密码+TOTP，或通过 XSS 窃取 Token | 推广域名绑定的 **Passkey/WebAuthn**、HttpOnly Cookie、Token Binding、缩短 Access Token 有效期 |
| **越权访问（IDOR / BOLA）** | 修改 URL 中的 `user_id` / `tenant_id` / `resource_id` 访问他人数据 | 所有接口统一经过 PDP 鉴权、服务端强校验资源所属租户、默认拒绝 |
| **权限提升（Privilege Escalation）** | 低权限用户篡改自身角色或利用高权限服务代为执行操作 | 禁止给高于自身权限的角色赋权、设置 Permission Boundary、敏感接口校验 `actor` 与 `subject` |
| **令牌滥用与重放** | 截获 Refresh Token 或 OAuth 授权码重复兑换 | 强制 PKCE + 一次性授权码、Refresh Token 轮换与重用检测（Reuse Detection） |
| **混淆代理人（Confused Deputy）** | 诱导高权限服务/AI Agent 代表攻击者访问攻击者无权访问的资源 | 校验调用来源与目标资源归属、委派令牌取权限交集、显式指定 `aud`（Audience） |
| **联邦配置漏洞** | 伪造 SAML 断言或篡改 OIDC `redirect_uri` / JWT `alg: none` | 严禁 `alg: none`、固定算法白名单、精确匹配 `redirect_uri`、严格校验 IdP 签名证书与 `iss`/`aud` |

---

## 四、身份治理（IGA）与合规要点

企业落地 IAM 通常需要应对 **SOC 2、ISO 27001、GDPR、等保 2.0** 等合规审计，核心检查点高度一致：

- **定期权限复核（Periodic Access Review）**：每季度/每半年对高权限角色、外部协作者账号与服务账号执行一次权限确认，超期未确认自动回收。
- **账号最小留存与隐私保护（GDPR）**：明确用户注销时 PII 数据的删除/脱敏策略，同时在不保留个人敏感信息的前提下维持安全审计链完整性。
- **全员强认证基线**：对管理员、生产环境访问、代码仓库与云控制台强制启用抗钓鱼 MFA。
- **可证明的控制有效性**：合规不仅是“做了安全措施”，还需要能随时导出**某时间点谁拥有哪些权限**以及**历次权限变更的审批与复核证据**。

---

## 延伸阅读

- [19. IAM 威胁建模（STRIDE）与红蓝攻防手册](19-threat-modeling-and-red-team.md)
- [20. IAM 测试体系、安全回归与性能压测指南](20-testing-and-benchmarking.md)
- [Runbook 02：账号接管与凭证泄露应急响应](../runbooks/02-incident-account-takeover.md)
- [Runbook 03：外部 IdP 宕机与 Break-glass 破冰 SOP](../runbooks/03-idp-outage-and-breakglass.md)
- [Checklist 01：企业大客户安全评审 IAM 自查表](../checklists/enterprise-security-review.md)
