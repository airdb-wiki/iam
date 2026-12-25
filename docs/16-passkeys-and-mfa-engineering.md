# 16. Passkey / WebAuthn 与现代 MFA 工程实践

密码体系在对抗大规模撞库与 AiTM（反向代理实时钓鱼）面前已经全面落伍。**Passkey（基于 WebAuthn / FIDO2）** 将公钥密码学与域名绑定（Origin Binding）结合，是目前兼顾最高安全性与最佳体验的认证方案。本文聚焦 Passkey 与现代 MFA 在生产系统中的落地细节。

---

## 一、WebAuthn / Passkey 工作流与核心校验点

```mermaid
sequenceDiagram
    actor User as 用户
    participant Browser as 浏览器 / 操作系统认证器
    participant RP as IAM 服务端 (Relying Party)

    Note over User,RP: 登录流程（Assertion / Authentication）
    User->>RP: 1. 点击 Passkey 登录（或触发 Conditional UI 自动填充）
    RP->>RP: 2. 生成 32 字节随机 challenge（存 Redis，TTL 2~5 分钟）
    RP-->>Browser: 3. 返回 PublicKeyCredentialRequestOptions (challenge, rpId, userVerification)
    Browser->>User: 4. 校验当前网页 Origin 归属 rpId，拉起 FaceID / TouchID / 安全密钥
    User-->>Browser: 5. 完成本地生物/PIN 验证，私钥签名 (authenticatorData || SHA256(clientDataJSON))
    Browser-->>RP: 6. 提交 credentialId, authenticatorData, clientDataJSON, signature
    RP->>RP: 7. 严格校验：challenge 匹配且立刻作废、origin/rpIdHash 一致、UP/UV 标志、公钥验签、signCount 递增检查
    RP-->>Browser: 8. 认证成功，签发会话
```

### 服务端必须落实的 6 条校验铁律
1. **Challenge 强随机且一次性消费**：至少 16~32 字节密码学随机数，校验时原子性取出并删除，防止重放攻击。
2. **严格校验 `clientDataJSON.origin` 与 `rpIdHash`**：确保签名发生在合法受信任域名下，这是 Passkey 抗钓鱼的核心根基。
3. **校验标志位 `UP`（User Present）与 `UV`（User Verified）**：
   - 若作为无密码单步多因素登录（同时证明“拥有设备”+“通过生物/PIN 验证”），必须要求 `userVerification: "required"` 且服务端验证 `UV == 1`。
4. **校验 `signCount`（克隆检测）**：
   - 对于硬件安全密钥，若新返回的 `signCount != 0` 且 `new_count <= stored_count`，高度怀疑私钥被非法克隆，应阻断登录并触发安全告警。
   - **注意**：云同步 Passkey（iCloud Keychain / Google Password Manager）按规范通常恒返回 `signCount = 0`，切勿误判为克隆！
5. **Conditional UI（无缝自动填充）**：在邮箱输入框设置 `autocomplete="username webauthn"`，用户点击输入框时浏览器直接弹出已保存的 Passkey，大幅提升转化率。
6. **区分 Synced Passkey 与 Device-Bound Passkey**：
   - **B2C / 普通企业员工**：推荐允许 Synced Passkey（多设备同步，大幅降低换手机锁死导致的客服成本）。
   - **高危特权管理员 / 金融合规（AAL3）**：可通过校验 `authenticatorData` 中的 `BE`（Backup Eligible）和 `BS`（Backup State）标志以及硬件 Attestation（MDS3），强制要求仅允许**不可导出、绑定硬件的安全密钥（Device-Bound）**。

---

## 二、传统 MFA 因子工程细节

### 1. TOTP（RFC 6238，Authenticator App）
- **密钥存储**：TOTP Shared Secret 属于服务端可读取机密，**必须经由 KMS 信封加密落库**，严禁明文存储。
- **防重放（Replay Protection）**：同一 30 秒时间步长（Time-Step）内的 6 位验证码一旦校验成功，必须记录 `last_used_time_step`，禁止在同一窗口内二次使用。
- **时间漂移容忍**：仅允许前后各 1 个窗口（`±30s`）容忍客户端时钟偏差，切勿放宽到 `±5` 窗口削弱抗爆破能力。
- **严格限流**：单用户 TOTP 连续失败 5 次即临时锁定并告警（6 位码空间仅 $10^6$，不限流极易被爆破）。

### 2. 短信 / 邮件 OTP 的降级定位
- **适用边界**：注册验证、低风险 B2C 登录、新设备通知。
- **风险控制**：
  - 验证码长度 ≥ 6 位，有效期 ≤ 5 分钟，验证一次即作废，单条验证码最多试错 3~5 次。
  - 发送通道必须防“短信轰炸/SMS Pumping 薅羊毛”（按手机号、IP、设备指纹分层限流 + 图形/行为风控 + 限制高危国际号段）。
  - 管理员与特权账号应禁止仅使用 SMS 作为唯一 MFA。

---

## 三、账号恢复（Account Recovery）——安全链最薄弱的一环

无论 Passkey 和 MFA 多坚固，如果“找回账号”只需一个低安全度的邮箱链接或几句客服话术，整体安全等级就会瞬间坍塌到最低点。

### 分级账号恢复策略
1. **预防优于恢复（多重备份）**：
   - 引导用户至少绑定 **2 个独立认证因子**（例如：手机 Passkey + 备用硬件密钥，或 Passkey + TOTP）。
2. **一次性恢复码（Recovery Codes）**：
   - 开启 MFA 时生成 8~10 组高熵恢复码（如 `ABCD-1234-EFGH`），**服务端仅存储哈希值**，仅在生成瞬间展示一次，使用即作废。
3. **企业 B2E / B2B 恢复**：
   - 由企业 IT 管理员在后台（经二次核验 + 审计记录）发起 MFA 重置，或通过已验证的企业 IdP（SSO）重新完成强认证。
4. **B2C 无备用因子恢复（高风险延迟恢复）**：
   - 对高价值账号采用 **延迟冷却期（Time-Delayed Recovery，如 24~72 小时）**：发起恢复后向所有历史受信任设备和旧邮箱/手机发送紧急告警，用户可一键中止恶意恢复；冷却期满后才允许重置凭证，并在重置后强制吊销全部旧会话。

---

## 四、自适应风控与 Step-Up 策略编排

现代 IAM 不应把所有登录一刀切地弹窗要求 MFA，而是基于实时上下文动态决策：

| 风险信号维度 | 典型检测特征 | 响应动作建议 |
| :--- | :--- | :--- |
| **设备信任度** | 已知受信任设备 Cookie/Passkey vs 全新陌生设备 | 陌生设备强制触发 MFA + 发送新设备登录邮件 |
| **网络与地理** | 住宅正常 IP vs 已知僵尸网络/Tor/数据中心代理；短时间跨洲“不可能旅行” | 高危 IP 触发强认证或直接拦截；不可能旅行触发账号保护冻结 |
| **行为特征** | 异常高频登录失败、同一 IP 撞库多账号、自动化脚本特征 | 渐进退避、限流、强制人机校验（注意合规无障碍） |
| **操作敏感度（Step-Up）** | 查看普通页面 vs 导出全量数据 / 添加 API Key / 修改 SSO 配置 / 删除租户 | 校验当前会话 `auth_time` 与 `amr`：若距上次强认证超过 10 分钟，强制重新完成 Passkey/MFA 验证 |
