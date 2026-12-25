# 09. B2B 企业级多租户实战

面向个人用户（B2C）的登录相对简单，但只要产品开始售卖给中大型企业客户（B2B SaaS / Enterprise），IAM 往往成为客户安全评审（Security Questionnaire）的必考项。本文拆解 B2B 多租户落地中最常见的 5 个棘手工程问题。

---

## 一、域名认领与自动登录路由（HRD）

大企业用户不希望每次登录都手动输入“企业标识/租户 Slug”，而是希望输入邮箱 `alice@acme.com` 后直接跳转到 Acme 的企业 IdP（Okta / Entra ID / 飞书）。这称为 **HRD（Home Realm Discovery）**。

### 实现要点
1. **域名所有权验证（Domain Verification）**：
   - 租户管理员配置 `@acme.com` 前，必须先通过在企业 DNS 添加指定 `TXT` 记录（如 `iam-verify=xxxx`）证明域名所有权，防止恶意租户劫持他人企业的登录流量。
   - 公共邮箱域名（`gmail.com`、`qq.com`、`outlook.com` 等）禁止被任何租户认领。
2. **Identifier-First 登录流**：
   - 第一步仅输入邮箱 -> 后端提取域名匹配已验证的租户 SSO 策略 -> 若命中强制 SSO，直接重定向至对应 IdP；否则进入密码 / Passkey / OTP 步骤。
   - **防枚举权衡**：为避免暴露企业是否启用了某平台，部分高敏感场景可在企业侧使用专属登录 URL（如 `https://app.example.com/sso/acme`）。

---

## 二、客户自带 IdP（BYO IdP）与自助配置

企业客户可能使用 Okta、Microsoft Entra ID、Google Workspace、Ping Identity、飞书、钉钉等各种 IdP，且不愿通过人工发邮件交换元数据。

### 关键设计
- **支持租户级多连接（Multiple Connections per Tenant）**：大型集团内部可能同时存在子公司 A（Okta）和子公司 B（Entra ID），需允许一个租户挂载多个 IdP 连接并按域名或邮箱列表路由。
- **自助配置向导（Self-Serve Admin Portal）**：提供临时一次性链接供客户 IT 管理员自助完成：
  1. 复制我方 SP Metadata URL / ACS URL / Entity ID 或 OIDC Redirect URI；
  2. 上传 IdP Metadata XML / 填写 OIDC Discovery URL；
  3. 配置属性映射（`email`、`name`、`groups` -> 本地角色）；
  4. 提供 **Dry-Run 测试登录**，验证通过后再切换为正式启用。
- **证书平滑轮换**：SAML 签名证书通常有 1~3 年有效期，我方必须支持同时配置 **Primary + Secondary 两张 IdP 公钥证书**，并在证书到期前 30/7 天自动发邮件提醒客户 IT 管理员。

---

## 三、账号冲突与合并（Account Linking & Takeover 防护）

B2B SaaS 中最经典的边缘故障：**员工 Alice 之前用公司邮箱 `alice@acme.com` 自行注册了免费账号（密码登录）；半年后 Acme 采购了企业版并开启了强制 SSO，此时 Alice 再次登录怎么办？**

```mermaid
flowchart TD
    Login["外部 IdP 断言返回\nemail=alice@acme.com, ext_sub=123"] --> MatchSub{"已存在 (provider_id, ext_sub) 映射?"}
    MatchSub -->|"是"| Direct["直接登录对应 Identity"]
    MatchSub -->|"否"| MatchEmail{"本地存在同邮箱 Identity?"}
    MatchEmail -->|"否"| Create["JIT 创建新 Identity + 绑定 ext_sub"]
    MatchEmail -->|"是"| Verified{"原账号邮箱已验证\n且 IdP 断言邮箱权威可信?"}
    Verified -->|"是 + 策略允许"| Link["安全关联 (Account Linking)\n记录审计日志，保留历史数据"]
    Verified -->|"否（未验证/不可信）"| Block["拒绝自动合并！\n防止预占邮箱劫持 (Pre-Account Takeover)"]
```

### 安全红线（防 Pre-Account Takeover）
- **绝对禁止将外部 IdP 账号自动合并到本地“未验证邮箱”的存量账号**：否则攻击者只需提前用目标员工邮箱注册一个未验证账号并设好密码，等受害者通过 SSO 登录后账号合并，攻击者就能用密码接管受害者账号。
- **正确做法**：
  - 租户开启“域名认领 + 强制 SSO”后，自动失效该域名下存量未验证账号，并禁止该域名成员继续使用本地密码登录（仅保留租户级 Break-glass 管理员例外）。
  - 账号合并后，强制吊销合并前遗留的所有旧 Session 与旧密码凭证。

---

## 四、多租户自定义角色与委托管理

企业客户通常不满足于硬编码的 `Admin / Member / Viewer` 三种角色，还会有如下诉求：

1. **权限目录分级（Permission Catalog）**：将细粒度权限按模块分组（如 `Billing`、`Security`、`Project`、`Audit`），对外暴露清晰的权限描述与依赖关系（例如勾选 `project:edit` 自动关联 `project:read`）。
2. **自定义角色（Custom Roles）**：允许租户管理员在平台预设权限集合内自由组合创建自定义角色（如“只读财务审计员”），并严格限制：**任何管理员只能授予自己已拥有的权限子集，防止自我提权**。
3. **群组到角色映射（IdP Group Mapping）**：支持将企业 IdP 通过 SAML/OIDC 或 SCIM 同步过来的群组（如 `eng-backend`）自动映射到指定租户角色或项目空间，实现权限变更完全在客户侧 IdP 闭环。
4. **租户切换与作用域隔离**：当用户同时属于租户 A 和租户 B 时，Token 与前端路由应显式绑定当前活跃的 `tenant_id`（如 `/t/{tenant_slug}/...`），切租户时签发新的租户作用域 Token，避免跨标签页误操作导致数据串户。

---

## 五、企业级合规附加项（Enterprise Readiness Checklist）

- [ ] **强制 SSO + 强制 MFA**：支持按租户维度独立开关。
- [ ] **租户级会话时长**：允许客户自定义 Idle Timeout（空闲超时）与 Absolute Timeout（绝对超时）。
- [ ] **IP 白名单（IP Allowlist）**：允许高安全客户限制仅从公司出口 IP/VPN 访问其租户资源。
- [ ] **租户级审计日志导出**：支持客户在控制台查看自身租户的审计日志，并通过 Webhook/SIEM 流式推送到客户自己的 Datadog / Splunk。
- [ ] **客户离网清理（Offboarding）**：合同到期后按约定保留期冻结访问、导出数据并彻底销毁该租户的凭证与密钥。
