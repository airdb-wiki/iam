# SCIM 2.0 属性映射与主流企业 IdP 兼容指南

虽然 SCIM 2.0 有明确标准（RFC 7643 / RFC 7644），但不同企业 IdP（Okta、Microsoft Entra ID、Google Workspace、飞书）在具体请求细节上有显著差异。本文档整理标准字段映射与生产踩坑指南。

---

## 一、核心字段映射规范

### User 资源（`urn:ietf:params:scim:schemas:core:2.0:User`）
| SCIM 字段 | 本地 IAM 映射字段 | 说明与校验规则 |
| :--- | :--- | :--- |
| `id` | `memberships.id`（服务端生成返回） | 租户内唯一，创建时返回给 IdP 作为后续更新主键 |
| `externalId` | `memberships.external_ref` | 客户 IdP 内部唯一 ID，同一租户内做幂等防重 |
| `userName` | `identity_identifiers` (`email`) | 按小写归一化存储；大小写不敏感匹配 |
| `emails[primary eq true].value` | `identity_identifiers` (`email`) | 若 `emails` 为空则回退读取 `userName`（如其为合法邮箱） |
| `name.formatted` / `displayName` | `identities.display_name` | 优先取 `displayName`，其次拼接 `givenName + familyName` |
| `active` | `memberships.status` | `false` 时立即置为 `suspended` 并吊销该租户下活跃 Session 与 Token |
| `urn:...:enterprise:2.0:User:department` | `identities.metadata.department` | 企业扩展字段，可用于 ABAC 属性或自动分组 |

### Group 资源（`urn:ietf:params:scim:schemas:core:2.0:Group`）
| SCIM 字段 | 本地 IAM 映射字段 | 说明 |
| :--- | :--- | :--- |
| `id` | `groups.id` | 服务端生成 |
| `externalId` | `groups.external_ref` | IdP 侧群组 ID |
| `displayName` | `groups.name` | 可映射到租户内角色或项目空间权限 |
| `members[].value` | `group_members.identity_id` | 注意转换为内部 `identity_id` 关联 |

---

## 二、主流 IdP 兼容差异与避坑清单

### 1. Microsoft Entra ID（原 Azure AD）的特殊行为
- **`PATCH` 路径与大小写不规范**：Entra ID 发送的 `op` 可能是大写 `"Replace"` / `"Add"` / `"Remove"`（RFC 要求大小写不敏感），且 `value` 可能是字符串 `"False"` 而非布尔 `false`，服务端必须做容错解析。
- **省略 `path` 的 `PATCH` 操作**：Entra ID 常发送 `{"op": "replace", "value": {"active": false, "name.givenName": "Alice"}}`（把点分路径直接放在 `value` 对象键里），解析器必须同时支持带 `path` 与不带 `path` 两种格式。
- **过滤语法**：同步前会调用 `GET /Users?filter=userName eq "alice@acme.com"` 检查用户是否已存在；请务必支持 `eq` 过滤器且不区分大小写。

### 2. Okta 的特殊行为
- **创建与停用流程**：Okta 取消分配应用时通常发送 `PATCH /Users/{id}` 将 `active` 改为 `false`，**很少调用 `DELETE /Users/{id}`**；因此 `active=false` 必须触发完整的离职/停用熔断逻辑。
- **Group Push 全量覆盖与增量 PATCH**：Okta 的 Group Push 在初始化或修复时可能发送 `PUT` 全量替换成员列表，日常变更发送 `PATCH` 增删单个成员；两者均需保证幂等与事务一致性。

### 3. 飞书 / 钉钉等国内企业目录对接
- **组织架构树 vs 扁平 Group**：国内企业普遍以多级部门树（Department Tree）组织员工，而 SCIM 2.0 原生 `Group` 是扁平模型。
- **建议解法**：同步时将部门路径（如 `研发部/基础架构/安全组`）作为 `Group` 或写入 `metadata.department_path`，并在授权侧通过 ReBAC 或父子关系表支持部门级权限继承。

---

## 三、SCIM 服务端实现安全底线

1. **严格租户隔离**：SCIM Bearer Token 必须与唯一 `tenant_id` 强绑定；禁止用租户 A 的 SCIM Token 查询或停用租户 B 的成员。
2. **禁止跨租户破坏全局身份**：某个企业通过 SCIM 停用 `alice@acme.com` 时，只应停用她在 **该租户内的 `membership`** 并吊销对应租户会话，不应误删她在其他无关租户下的合法身份（除非该身份仅归属于此租户的企业托管账号）。
3. **支持软错误与重试幂等**：对重复创建已存在邮箱的 `POST /Users`，返回标准 `409 Conflict`（带 `scimType: "uniqueness"`）或在已验证归属同租户时幂等关联。
4. **速率限制与大群组分页**：大企业首次全量同步可能瞬间涌入数万条请求，SCIM 端点应单独限流池（避免挤占正常登录与数据面资源），并对大群组成员列表严格按 `startIndex` / `count` 分页返回。
