# Runbook 01：JWKS 签名密钥常规轮换与紧急吊销 SOP

> **适用场景**：JWT 签名私钥例行周期性轮换（建议每 60~90 天），或疑似私钥泄露时的紧急止血吊销。  
> **关联文档**：[11. 高可用、性能与运维工程](../docs/11-reliability-and-ops.md)

---

## 一、前置参数核对

在执行轮换前，确认当前线上核心配置参数：
- `MAX_JWKS_CACHE_TTL`：网关与下游业务服务缓存 `/.well-known/jwks.json` 的最大时长（典型值：10~30 分钟）。
- `MAX_ACCESS_TOKEN_TTL`：线上签发 Access Token 的最大有效期（典型值：15 分钟）。
- `SIGNING_ALG`：允许的非对称签名算法（如 `EdDSA` 或 `ES256`）。

---

## 二、标准无中断轮换步骤（Routine Rotation）

### Step 1：生成并发布新公钥（仅验证，不签发）
1. 在 KMS / HSM 中创建新非对称密钥对，分配唯一 `kid`（建议含日期与序号，如 `key_2026_12_b`）。
2. 将 `K_new` 公钥写入 JWKS 发布列表，状态标记为 `verify_only`。此时 `/.well-known/jwks.json` 同时返回 `[K_old, K_new]`。
3. **验证**：请求 `GET /.well-known/jwks.json` 确认两个 `kid` 均已可见且 `Cache-Control` 正常。
4. **等待窗口 1**：至少等待 `2 × MAX_JWKS_CACHE_TTL`（例如 1 小时），确保所有边缘网关与微服务本地缓存均已拉取 `K_new`。

### Step 2：切换签发密钥（Sign with `K_new`）
1. 将 IAM AuthN 节点的活跃签发密钥切换为 `K_new`（`K_old` 保持 `verify_only`）。
2. **观测指标（持续 15 分钟）**：
   - 网关 `401 invalid_signature` / `unknown_kid` 错误率应保持基线（≈ 0）。
   - 抽查新签发 JWT Header 确认 `kid == key_2026_12_b`。
3. **等待窗口 2**：至少等待 `2 × MAX_ACCESS_TOKEN_TTL`（例如 30 分钟），确保所有由 `K_old` 签发的 Access Token 全部自然过期。

### Step 3：下线旧公钥并安全销毁私钥
1. 从 `/.well-known/jwks.json` 移除 `K_old`。
2. 观察 15 分钟确认无遗留流量报错。
3. 在 KMS 中将 `K_old` 私钥置为 `Disabled` 并按合规计划延时销毁（如 7 天后彻底销毁）。
4. 记录本次轮换审计工单与时间点。

---

## 三、紧急泄露吊销流程（Emergency Revocation）

**触发条件**：确认或高度怀疑当前签名私钥 `K_old` 泄露。此时**以安全止血为最高优先级**，跳过自然等待窗口：

1. **立即签发新密钥**：生成 `K_emergency`，并直接将 `/.well-known/jwks.json` 替换为仅包含 `[K_emergency]`（**立刻移除 `K_old`**）。
2. **主动推送缓存失效**：向所有 API 网关与微服务广播 JWKS 强制刷新事件（Bypass Cache TTL）。
3. **强制切换签发**：AuthN 节点立即改用 `K_emergency` 签发新令牌。
4. **评估会话冲击与放行保护**：旧 Access Token 将在秒级内全部失效，客户端会自动触发 Refresh Token 刷新流；严密监控 `/oauth2/token` 流量峰值，必要时临时扩容 AuthN 节点。
5. **事后审计**：排查 `K_old` 疑似泄露窗口内的全部高危审计日志，检查是否存在伪造 Token 执行的越权或提权操作。
