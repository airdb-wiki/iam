# Runbook 02：账号接管（ATO）与凭证泄露应急响应 SOP

> **适用场景**：告警发现高危账号被异常接管、API Key/Refresh Token 泄露至公网（如 GitHub Secret Scanning 告警）、或某租户出现大规模撞库与越权导出。  
> **关联文档**：[06. 安全治理、风控与合规](../docs/06-security-and-governance.md)、[19. IAM 威胁建模](../docs/19-threat-modeling-and-red-team.md)

---

## 一、黄金 5 分钟止血动作（Containment）

1. **锁定受影响主体**：
   - 将受影响 `identity_id` 状态置为 `suspended`（若仅单租户泄露，先冻结该租户 `membership`）。
   - 更新该主体的 `tokens_valid_after = NOW()` 并广播至全网网关与 Redis，确保所有在途 Access Token 秒级失效。
2. **全量吊销活跃凭证与会话**：
   - 按 `identity_id` 吊销全部未过期的 `refresh_tokens`（整家族吊销）与服务端 Session。
   - 若涉及 API Key / PAT / OAuth Client Secret 泄露：立即将该凭证 `revoked_at = NOW()` 并触发网关黑名单广播。
   - 若涉及 AI Agent 委派越权：立即触发该 Agent 实例或会话的 Kill Switch，阻断在途子 Agent 调用。
3. **阻断攻击来源（不误伤正常租户前提下）**：
   - 在 WAF / 网关临时封禁确认的恶意源 IP/ASN，开启高危接口步进认证（Step-Up MFA）。

---

## 二、影响面排查与取证（Investigation）

按时间窗口（建议自疑似入侵时间前 24 小时起）检索不可篡改 `audit_logs`：

1. **检查持久化后门（Persistence）**：
   - 攻击者是否新增了新的 Passkey / TOTP / 备用邮箱 / Recovery Codes？
   - 是否创建了新的 API Key、Service Account、OAuth App 或 Webhook？
   - 是否在租户内邀请了陌生账号或提升了其他账号的角色权限？
   - 是否修改了租户 SSO 配置或安全策略（如关闭强制 MFA、放宽 IP 白名单）？
2. **检查数据外泄（Exfiltration）**：
   - 按该 `actor_id` 及同一 `ip_address`/`trace_id` 关联业务审计日志，核查是否有批量数据导出、敏感文档读取或数据库查询。

---

## 三、安全恢复与用户通知（Recovery）

1. **彻底清理所有非本人绑定的持久化凭证与权限变更**（逐项对照排查记录回滚）。
2. **凭证重置**：
   - 强制要求用户通过独立受信任通道（企业 IdP 或验证身份后的客服流程）重新绑定 Passkey/MFA 并重置密码。
3. **解封与持续观察**：
   - 恢复 `status = 'active'`，并将该账号加入 72 小时高敏告警观察名单。
4. **合规通告与复盘（Postmortem）**：
   - 评估是否触发客户告知或监管上报义务（如 GDPR 72 小时通报）；输出根因分析与防回归改进项（如补全 Secret Scanning、收紧 Scope 或升级 Passkey）。
