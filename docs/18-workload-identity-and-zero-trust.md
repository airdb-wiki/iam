# 18. 云原生工作负载身份（Workload Identity）与零信任实践

在传统架构中，服务间互信通常依赖“内网 IP 白名单 + 静态长期 AK/SK（或写死在环境变量里的数据库密码）”。在云原生与多云环境下，容器 IP 随时漂移、一旦单个节点失陷内网即被横向打穿，而静态密钥泄露更是云安全事件的头号元凶。

**Workload Identity（工作负载身份）** 的核心目标是：**不分发任何静态长期密钥（Secret Zero 最小化），由运行时平台通过密码学证明自动为每个工作负载签发短效、可验证的加密身份凭证。**

---

## 一、静态密钥 vs Workload Identity

| 维度 | 传统静态 AK/SK / Client Secret | 现代 Workload Identity（OIDC Federation / SPIFFE） |
| :--- | :--- | :--- |
| **凭证生命周期** | 数月 ~ 永久（极少真正轮换） | **分钟级 ~ 小时级**（自动续期轮换） |
| **泄露影响面** | 攻击者带出外网即可长期任意复用 | 极短窗口自动过期；配合 mTLS/绑定属性难以异地复用 |
| **分发方式** | 人工复制粘贴进 CI 变量 / K8s Secret / 代码库 | 平台基于工作负载运行时证明（Attestation）自动注入 |
| **运维负担** | 轮换易导致业务中断，普遍不敢轮换 | 全自动无感轮换，零人工干预 |

---

## 二、三大核心落地模式

### 1. Kubernetes Projected ServiceAccount Token + OIDC Federation
现代 K8s（1.21+）通过 `Projected Volume` 向 Pod 挂载**短效（默认 1 小时）、绑定受众（`aud`）、由集群 OIDC Issuer 签名的 JWT**，替代老旧永不过期的 Secret Token。

```mermaid
sequenceDiagram
    participant Pod as 业务 Pod (K8s ServiceAccount)
    participant K8s as K8s API Server / OIDC Issuer
    participant IAM as 云厂商 IAM / 自建 STS
    participant Res as 下游目标资源 (DB / Object Storage / API)

    K8s->>Pod: 1. 自动挂载并定期刷新短效 SA JWT (aud=sts.example.com, exp=1h)
    Pod->>IAM: 2. AssumeRoleWithWebIdentity (提交 SA JWT)
    IAM->>K8s: 3. 校验 JWT 签名 (JWKS) 及 sub=system:serviceaccount:prod:billing-svc
    IAM-->>Pod: 4. 签发短效目标访问凭证 (TTL=15m)
    Pod->>Res: 5. 携带短效凭证访问资源
```

- **适用场景**：AWS IRSA / Pod Identity、GCP Workload Identity Federation、自建 K8s 微服务调用内部 IAM STS。
- **关键约束**：STS 侧信任策略必须同时校验 `iss`、`aud` 和精确的 `sub`（包含 Namespace 与 ServiceAccount 名称），绝不允许通配符放行整个集群。

### 2. CI/CD 无密钥部署（GitHub Actions / GitLab CI OIDC）
- **痛点**：过去把云厂商 AK/SK 填进 GitHub Secrets，一旦仓库被拉起恶意 PR 或 Secret 泄露即全线沦陷。
- **现代方案**：CI Runner 运行时向 GitHub/GitLab 申请一次性 OIDC JWT（内含 `repository`、`ref`、`environment`、`job_workflow_ref` 等防篡改声明），直接向 IAM STS 换取短效部署凭证。
- **强约束策略**：仅允许 `repository == "org/repo"` 且 `ref == "refs/heads/main"` 且 `environment == "production"` 的流水线换取生产部署角色，PR 分支一律拒绝。

### 3. SPIFFE / SPIRE（跨集群、跨云、混合架构统一身份）
当基础设施横跨多个 K8s 集群、物理机与多朵公有云时，**SPIFFE（CNCF 毕业标准）** 提供与底层平台解耦的统一工作负载身份：
- **SPIFFE ID**：标准 URI 格式 `spiffe://<trust-domain>/<workload-identifier>`（例如 `spiffe://prod.example.com/ns/payments/sa/checkout`）。
- **SVID（SPIFFE Verifiable Identity Document）**：
  - **X.509-SVID**：短效客户端证书，直接用于服务间 **mTLS** 双向加密与认证。
  - **JWT-SVID**：短效 JWT，适用于需跨越七层代理/负载均衡传递工作负载身份的场景。
- **双层证明（Node Attestation + Workload Attestation）**：SPIRE 先验证宿主机节点身份（如云厂商实例元数据签名、TPM），再验证具体进程/Pod 的内核与容器属性，通过本地 Unix Domain Socket 注入 SVID，全过程不落盘任何静态私钥。

---

## 三、双层零信任：传输层身份 + 应用层用户身份

在零信任微服务架构中，绝不能因为服务 A 通过了 mTLS 就允许它代表任意用户访问服务 B：

```mermaid
flowchart LR
    User["终端用户\n(User JWT: sub=usr_alice)"] --> GW["API Gateway"]
    GW -->|"mTLS (X.509 SVID: gw)\n+ User/Delegation JWT"| SvcA["订单服务 (spiffe://.../order)"]
    SvcA -->|"mTLS (X.509 SVID: order)\n+ Token Exchange (sub=usr_alice, act=order)"| SvcB["支付服务 (spiffe://.../payment)"]
```

- **第一层（Transport / Workload Identity）**：通过 mTLS（SPIFFE / Istio / Linkerd）确认“**是哪个合法微服务在调用我**”，阻止未授权服务或横向渗透容器直接连入后端接口。
- **第二层（End-User / Delegated Identity）**：通过经由 STS 交换的衰减 JWT 确认“**它正在代表哪个终端用户、拥有什么最小 Scope**”。
- **组合判定**：`支付服务` 在 PDP 中同时校验：`caller_workload == "order"` **AND** `user_has_permission(usr_alice, "payment:create", order_id)`。

---

## 四、落地路线图建议

1. **清盘静态密钥**：扫描全代码库、CI/CD 变量与 K8s Secrets，建立静态 AK/SK 清单与归属人台账。
2. **优先改造高危入口**：先将 CI/CD 发布流水线与生产核心 K8s 工作负载切换为 OIDC Federation。
3. **补齐服务间 mTLS**：通过 Service Mesh 或 SPIRE 在核心支付/数据服务间启用强制 mTLS（`STRICT` 模式）。
4. **建立静态密钥禁令（Policy Guardrail）**：在 IAM 控制面默认禁止为新服务签发永不过期的静态密钥，仅对确实不支持联邦的遗留第三方保留带到期时间与审批流的豁免通道。
