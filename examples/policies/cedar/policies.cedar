// ============================================================================
// AirDB IAM - AWS Cedar 多租户 + MFA 护栏 + AI Agent 委派策略示例
// 语义规则：任何 forbid 规则命中即无条件拒绝；否则至少命中一条 permit 才放行。
// ============================================================================

// [Guardrail 1] 强制多租户隔离：主体所属租户与目标资源所属租户必须一致
forbid (
    principal,
    action,
    resource
)
when {
    principal.tenant_id != resource.tenant_id
};

// [Guardrail 2] 停用账号拦截
forbid (
    principal,
    action,
    resource
)
when {
    principal.status != "active"
};

// [Guardrail 3] 机密文档必须已完成强认证（MFA）
forbid (
    principal,
    action,
    resource
)
when {
    resource.classification == "confidential" &&
    !context.mfa_verified
};

// [Guardrail 4] AI Agent 委派安全边界：禁止直接删除文档（需走人工审批流）
forbid (
    principal,
    action == AirDB::Action::"document:delete",
    resource
)
when {
    context.actor_type == "ai_agent"
};

// [Guardrail 5] AI Agent 委派权限交集：必须同时命中本次任务授予的 Scope
forbid (
    principal,
    action == AirDB::Action::"document:edit",
    resource
)
when {
    context.actor_type == "ai_agent" &&
    !context.task_scopes.contains("document:edit")
};

// [Permit 1] 租户管理员拥有本租户文档完整管理权
permit (
    principal in AirDB::Group::"tenant_admins",
    action in [
        AirDB::Action::"document:view",
        AirDB::Action::"document:edit",
        AirDB::Action::"document:delete"
    ],
    resource
);

// [Permit 2] 文档所有者可查看、编辑与删除
permit (
    principal,
    action in [
        AirDB::Action::"document:view",
        AirDB::Action::"document:edit",
        AirDB::Action::"document:delete"
    ],
    resource
)
when {
    resource.owner_id == principal.id
};

// [Permit 3] 被共享的编辑者可查看与编辑（非归档状态）
permit (
    principal,
    action in [
        AirDB::Action::"document:view",
        AirDB::Action::"document:edit"
    ],
    resource
)
when {
    resource.editors.contains(principal.id) &&
    !resource.archived
};

// [Permit 4] 被共享的只读者可查看
permit (
    principal,
    action == AirDB::Action::"document:view",
    resource
)
when {
    resource.viewers.contains(principal.id)
};
