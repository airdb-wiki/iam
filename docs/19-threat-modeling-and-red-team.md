# 19. IAM 威胁建模（STRIDE）与红蓝攻防手册

IAM 是全站价值最高的攻击面。构建 IAM 时不能只考虑“正常流程跑通”，必须以攻击者视角系统化做**威胁建模（Threat Modeling）**，并针对历史高频真实漏洞提前设立不可绕过的工程防线。

---

## 一、基于 STRIDE 的 IAM 威胁矩阵

| STRIDE 维度 | IAM 典型攻击场景 | 核心技术防线 |
| :--- | :--- | :--- |
| **S - Spoofing（身份仿冒）** | 撞库、AiTM 钓鱼、伪造 JWT（`alg: none` / 密钥混淆）、伪造 SAML 断言、仿冒内部微服务 Header | Passkey/WebAuthn、强制算法白名单、mTLS 保护内部链路、网关剥离外部不可信 `X-Identity-*` Header |
| **T - Tampering（数据篡改）** | 篡改 OAuth `redirect_uri`/`scope`、篡改 JWT Payload、篡改审计日志掩盖入侵痕迹 | PAR（RFC 9126）、严格精确匹配白名单、非对称签名、审计日志 WORM 不可篡改存储 |
| **R - Repudiation（抵赖）** | 管理员删除生产数据后否认操作、AI Agent 越权操作无法追溯源头用户 | 全链路 5W1H 审计日志、双主体记录（`sub` + `act`）、服务端可信 UTC 时间戳 |
| **I - Information Disclosure（信息泄露）** | 登录/找回密码接口枚举注册邮箱、JWT 泄露 PII、错误日志打印明文 Token/Password、IDOR 跨租户探测 | 统一登录失败文案、JWT 最小化 Claim、日志脱敏中间件、跨租户敏感资源返回 `404` |
| **D - Denial of Service（拒绝服务）** | 登录接口暴力爆破锁死合法用户、ReBAC 关系图构造超深嵌套/环路拖垮 PDP、刷新风暴打挂 `/token` | 分维度限流（IP+账号分离，避免轻易永久封号）、ReBAC 限制最大递归深度与超时、Token `exp` 加随机抖动 |
| **E - Elevation of Privilege（权限提升）** | 租户管理员创建超出自身权限的角色、Pre-Account Takeover、Prompt Injection 诱导 AI Agent 越权、混淆代理人 | 赋权上限校验（不可授出高于自身的权限）、Permission Boundary、未验证邮箱禁止自动合并、Agent 权限交集与 HITL |

---

## 二、12 个高频真实漏洞模式与防线速查

### 认证与协议层（AuthN）
1. **JWT 算法混淆攻击（RS256 → HS256 / `alg: none`）**
   - *攻击*：攻击者将服务端公开的 RSA 公钥当作 HMAC 对称密钥来签发伪造 Token，并将 Header 改为 `HS256`。
   - *防线*：验签库**显式硬编码允许的算法白名单**（如仅允许 `["EdDSA", "ES256"]`），严禁信任 Token Header 里的 `alg` 字段决定验签模式。
2. **OAuth `redirect_uri` 绕过（前缀/子域/路径穿越）**
   - *攻击*：利用 `https://app.example.com.evil.com`、`https://app.example.com/callback/../../open-redirect` 窃取授权码。
   - *防线*：严格全字符串精确匹配（不做正则或前缀匹配），并审计回调域名下不存在 Open Redirect。
3. **SAML XML 签名包装攻击（XSW, XML Signature Wrapping）**
   - *攻击*：保留 IdP 合法签名节点，但移动 XML DOM 结构使验签逻辑验证合法片段、业务逻辑读取攻击者伪造的 `NameID`。
   - *防线*：使用经过严格安全审计的成熟 SAML 库，禁用外部实体解析（防 XXE），确保验签节点与提取断言的节点为同一精确 DOM 引用。
4. **预占邮箱接管（Pre-Account Takeover）**
   - *攻击*：攻击者用受害者公司邮箱先注册本地账号（未验证邮箱），待受害者首次用 Google/企业 SSO 登录时系统按邮箱自动合并，攻击者随后用之前设的密码登录。
   - *防线*：绝不将外部联邦账号自动合并至未验证的本地账号；合并成功后必须重置/失效旧密码并吊销旧会话（详见 [09-b2b-multi-tenancy.md](09-b2b-multi-tenancy.md)）。
5. **Refresh Token 并发竞态与窃取重放**
   - *攻击*：攻击者窃取 Refresh Token 并在后台静默持续刷新；或者客户端多标签页并发刷新导致误触发吊销。
   - *防线*：使用数据库事务原子执行 Rotation + Reuse Detection；针对前端多标签页合法并发，引入极短宽限窗口（如 5~10 秒内同指纹重试返回同一次新 Token，但不放宽异地重放）。
6. **设备码钓鱼（Device Code Phishing）**
   - *攻击*：攻击者发起合法 CLI 登录拿到 `user_code`，诱骗企业员工打开真实官方确认页输入该码，从而拿到员工的完整 SSO 令牌。
   - *防线*：在确认页醒目展示发起终端的地理位置/IP/客户端风险提示，高安全企业租户支持策略禁用 Device Flow。

### 授权与多租户层（AuthZ）
7. **跨租户对象级越权（Tenant IDOR / BOLA）**
   - *攻击*：用户登录租户 A 后，请求 `GET /v1/docs/{tenant_B_doc_id}`。
   - *防线*：PDP 与数据库层（RLS）双重绑定 `tenant_id`，资源查询 SQL 强制带 `AND tenant_id = $current_tenant`。
8. **HTTP Header 信任边界击穿**
   - *攻击*：内网某个边缘服务或调试入口绕过网关直接暴露，攻击者伪造 `X-Identity-Id: usr_admin` 直连微服务。
   - *防线*：网关入口强制剥离所有外部传入的 `X-Identity-*` Header；更优方案是微服务仅信任带有短效签名或经 mTLS 验证的内部上下文令牌。
9. **批量接口与 GraphQL 嵌套绕过**
   - *攻击*：单条查询接口做了鉴权，但批量导出、搜索索引（Elasticsearch）或 GraphQL 嵌套字段漏了 PDP 校验。
   - *防线*：鉴权下沉至数据访问/领域服务层（而非仅在单个 Controller 路由上打注解），搜索索引强制同步权限 ACL/租户过滤条件。
10. **管理端权限提升（Privilege Escalation via Role Editing）**
    - *攻击*：仅拥有 `role:manage` 权限的普通管理员，创建一个包含 `tenant:owner` 权限的新角色并赋给自己。
    - *防线*：强制执行“**子集约束**”——任何主体创建或修改角色时，目标角色的权限集合必须是操作者当前自身有效权限的子集。

### 机器与 AI Agent 层（NHI / Agent）
11. **长期静态凭证泄露（Git / 日志 / 镜像）**
    - *攻击*：开发者把 API Key 或 `client_secret` 误提交到 Git 仓库或打印在错误堆栈里。
    - *防线*：凭证加固定前缀（如 `airdb_live_...`）配合 Git Secret Scanning 自动秒级吊销；优先迁移至 Workload Identity 短效凭证。
12. **AI Agent 间接提示词注入导致混淆代理人攻击**
    - *攻击*：恶意外部文档内嵌指令诱导 Agent 调用高危外发/删库工具。
    - *防线*：Token Exchange 衰减授权（权限交集原则）+ 高危写/外发动作强制 Human-in-the-Loop（绑定精确参数哈希确认）。

---

## 三、红蓝演练与安全评审必测项

每次重大 IAM 架构发布前，建议安全团队执行以下针对性验证：
- [ ] **令牌篡改测试**：修改 JWT `alg`、`sub`、`tid`、`aud`、`exp` 及使用过期 `kid`，确认 100% 返回 `401`。
- [ ] **离职熔断时效测试**：停用测试账号后，在 5 秒内并发使用旧 Access Token、Refresh Token、API Key、WebSocket 长连接发起请求，确认全部被阻断。
- [ ] **跨租户模糊测试（Fuzzing）**：使用租户 A 的合法 Token 遍历租户 B 的所有资源 ID（涵盖 REST、GraphQL、导出任务、文件预签名 URL），确认 0 泄露。
- [ ] **降权一致性测试**：回收用户某文件夹 `editor` 权限后，立即发起编辑与列表查询，验证不存在因缓存延迟导致的长窗口越权。
