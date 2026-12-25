# 20. IAM 测试体系、安全回归与性能压测指南

IAM 系统的 Bug 具有极高的不对称性：一次普通的 UI 改动顶多影响局部展示，而一条授权逻辑或 Token 校验的回归 Bug，可能导致全站越权或全站无法登录。因此 IAM 必须建立**分层自动化测试 + 协议一致性测试 + 性能与混沌压测**的完整质量体系。

---

## 一、IAM 测试金字塔与核心覆盖面

```mermaid
flowchart TB
    L4["L4 混沌与性能压测\n登录风暴 / PDP 吞吐 P99 / Redis 宕机演练"]
    L3["L3 协议一致性与端到端集成测试\nOIDC Conformance / SAML / SCIM / 浏览器 Passkey"]
    L2["L2 授权矩阵与安全回归测试\nRBAC+ABAC+ReBAC 正负向矩阵 / 租户隔离 / 委派边界"]
    L1["L1 单元测试与属性测试\n密码学验签 / PKCE / 状态机 / 策略 DSL 单测"]
    L4 --> L3 --> L2 --> L1
```

---

## 二、授权矩阵测试（Authorization Matrix Testing）

手工点几下页面永远测不全复杂权限系统。生产级 IAM 应将授权验证写为**数据驱动的真值矩阵（Truth Table）**，每次 PR 强制跑通：

| 测试用例类别 | 必须覆盖的断言（Assert） |
| :--- | :--- |
| **正向基线（Positive）** | Owner / Admin / 继承 Editor / 直接共享 Viewer 均能执行各自预期动作 |
| **默认拒绝（Implicit Deny）** | 无任何角色绑定、空 Scope、未知 Action 一律拒绝 |
| **显式拒绝优先（Explicit Deny）** | 即使同时拥有 `Admin` 角色，只要命中 `forbid` / `deny`（如未 MFA、超出 Permission Boundary）必拒绝 |
| **多租户硬隔离（Tenant Isolation）** | 租户 A 的 `Owner` 对租户 B 的任意资源执行 `view` / `edit` / `delete` 必拒绝 |
| **AI Agent 委派交集** | 用户是 Owner 但 Agent 仅有只读边界 → 写/删必拒绝；Agent 有写权限但用户是 Viewer → 写必拒绝 |
| **临时权限与过期（JIT TTL）** | 角色绑定 `expires_at < now()` 时立即拒绝；刚续期后立即放行 |
| **边界与异常输入** | 空 `tenant_id`、非法 `resource_id` 格式、超深嵌套群组（如 20 层循环引用）能安全拒绝且不 OOM/超时 |

> 具体策略单测样例可直接参考 [examples/policies/openfga/tests.yaml](../examples/policies/openfga/tests.yaml) 与 [examples/policies/opa/authz_test.rego](../examples/policies/opa/authz_test.rego)。

---

## 三、标准协议一致性测试（Conformance Testing）

自研或二次开发协议栈时，不要凭感觉验证，应直接使用业界官方一致性测试套件：

1. **OIDC / OAuth 2.0**：使用 **OpenID Foundation Conformance Suite**（支持 Docker 本地运行），覆盖 Basic OP、Dynamic、PKCE、PAR、DPoP、FAPI 2.0 安全基线测试。
2. **SCIM 2.0**：使用 **Microsoft Entra SCIM Validator** 或开源 `scim2-compliance-test-suite`，重点覆盖 `PATCH` 多格式操作、分页 `startIndex/count`、大小写不敏感的 `userName` 过滤以及 `active: false` 停用幂等性。
3. **WebAuthn / Passkey**：使用浏览器 DevTools Virtual Authenticator（Playwright / WebDriver BiDi 自动化支持虚拟认证器）完成注册、登录、`UV=true` 校验、多凭证管理与 `signCount` 异常模拟的端到端自动化测试。

---

## 四、数据面性能压测模型与基准

### 1. 典型压测场景设计
不要只测单接口空跑 QPS，必须还原真实的 IAM 流量分布：

| 压测场景 | 模拟流量特征 | 核心观测指标 |
| :--- | :--- | :--- |
| **日常混合读写** | 85% `PDP Check` + 10% `ListObjects` + 4% `Token Refresh` + 1% `Login / 策略写` | PDP P99 < 10ms；错误率 = 0 |
| **登录与刷新风暴（Thundering Herd）** | 模拟发版/早高峰 60 秒内 10 倍日常并发涌入 `/oauth2/token` 与密码 Argon2id 校验 | **注意**：Argon2id 是故意 CPU/内存密集型的，必须与数据面验签/PDP 服务**物理隔离部署**，防止登录峰值拖垮全站 API 鉴权 |
| **热点大租户压测** | 单个 10 万人群组/超深文件夹树的租户高频变更成员并并发执行 `Check` | 缓存击穿防护（Singleflight）、数据库只读副本 CPU、失效广播延迟 |
| **吊销时效压测** | 高并发业务请求下触发账号停用与 `Refresh Token` 家族吊销 | 统计从写库成功到全节点拒绝旧凭证的 P99 传播延迟（目标 ≤ 5s） |

### 2. 混沌工程（Chaos Engineering）演练项
- **Redis 节点主从切换 / 局部不可用**：验证会话读写与黑名单查询的降级行为是否符合预期（不发生误放行 Fail-Open）。
- **控制面主库只读 / 短暂中断**：验证数据面网关与 PDP 能否依赖本地缓存与只读副本保持存量用户正常鉴权。
- **外部企业 IdP 响应超时（如 30 秒卡死）**：验证我方 OIDC/SAML 客户端配置了严格连接/读超时与熔断，不会耗尽全局线程池影响其他租户登录。
