package iam.authz

import rego.v1

# 默认拒绝（Fail-Closed）
default decision := {
    "allow": false,
    "require_approval": false,
    "reasons": ["implicit_deny"],
}

# 最终决策计算：
# 1. 命中任何 hard_deny -> 直接拒绝并返回全部原因
# 2. AI Agent 执行高危动作且用户本身有权 -> 返回 require_approval（触发 HITL 人工确认）
# 3. 无 deny 且命中 permit -> 放行
decision := {
    "allow": false,
    "require_approval": false,
    "reasons": sort(hard_deny),
} if {
    count(hard_deny) > 0
} else := {
    "allow": false,
    "require_approval": true,
    "reasons": ["agent_high_risk_requires_hitl"],
} if {
    requires_hitl
    permit
} else := {
    "allow": true,
    "require_approval": false,
    "reasons": ["permitted"],
} if {
    permit
}

# ----------------------------------------------------------------------------
# 显式拒绝护栏（Hard Deny）
# ----------------------------------------------------------------------------

hard_deny contains "inactive_principal" if {
    input.principal.status != "active"
}

hard_deny contains "cross_tenant_access" if {
    input.principal.tenant_id != input.resource.tenant_id
}

hard_deny contains "mfa_required_for_confidential" if {
    input.resource.classification == "confidential"
    not input.context.mfa_verified
}

hard_deny contains "archived_document_immutable" if {
    input.resource.archived == true
    input.action == "document:edit"
}

hard_deny contains "agent_scope_exceeded" if {
    input.context.actor_type == "ai_agent"
    not input.action in input.context.task_scopes
}

# AI Agent 删除动作即使在任务 Scope 内，也强制走 HITL 二次确认
requires_hitl if {
    input.context.actor_type == "ai_agent"
    input.action == "document:delete"
    not input.context.hitl_approved
}

# ----------------------------------------------------------------------------
# 正向授权规则（Permit）
# ----------------------------------------------------------------------------

permit if {
    "tenant_admin" in input.principal.roles
    input.action in {"document:view", "document:edit", "document:delete"}
}

permit if {
    input.resource.owner_id == input.principal.id
    input.action in {"document:view", "document:edit", "document:delete"}
}

permit if {
    input.principal.id in input.resource.editors
    input.action in {"document:view", "document:edit"}
}

permit if {
    input.principal.id in input.resource.viewers
    input.action == "document:view"
}
