package iam.authz_test

import data.iam.authz
import rego.v1

base_input := {
    "principal": {
        "id": "usr_alice",
        "tenant_id": "tnt_acme",
        "status": "active",
        "roles": ["member"],
    },
    "action": "document:edit",
    "resource": {
        "id": "doc_1",
        "tenant_id": "tnt_acme",
        "owner_id": "usr_alice",
        "classification": "internal",
        "archived": false,
        "editors": [],
        "viewers": [],
    },
    "context": {
        "mfa_verified": true,
        "actor_type": "human",
        "task_scopes": [],
        "hitl_approved": false,
    },
}

test_owner_can_edit_internal_doc if {
    res := authz.decision with input as base_input
    res.allow == true
}

test_cross_tenant_admin_is_denied if {
    inp := object.union(base_input, {
        "principal": {
            "id": "usr_eve",
            "tenant_id": "tnt_other",
            "status": "active",
            "roles": ["tenant_admin"],
        },
    })
    res := authz.decision with input as inp
    res.allow == false
    "cross_tenant_access" in res.reasons
}

test_confidential_doc_requires_mfa if {
    inp := object.union(base_input, {
        "resource": object.union(base_input.resource, {"classification": "confidential"}),
        "context": object.union(base_input.context, {"mfa_verified": false}),
    })
    res := authz.decision with input as inp
    res.allow == false
    "mfa_required_for_confidential" in res.reasons
}

test_agent_cannot_exceed_task_scope if {
    inp := object.union(base_input, {
        "action": "document:edit",
        "context": object.union(base_input.context, {
            "actor_type": "ai_agent",
            "task_scopes": ["document:view"],
        }),
    })
    res := authz.decision with input as inp
    res.allow == false
    "agent_scope_exceeded" in res.reasons
}

test_agent_delete_requires_hitl_even_for_owner if {
    inp := object.union(base_input, {
        "action": "document:delete",
        "context": object.union(base_input.context, {
            "actor_type": "ai_agent",
            "task_scopes": ["document:delete"],
            "hitl_approved": false,
        }),
    })
    res := authz.decision with input as inp
    res.allow == false
    res.require_approval == true
}

test_agent_delete_allowed_after_hitl_approval if {
    inp := object.union(base_input, {
        "action": "document:delete",
        "context": object.union(base_input.context, {
            "actor_type": "ai_agent",
            "task_scopes": ["document:delete"],
            "hitl_approved": true,
        }),
    })
    res := authz.decision with input as inp
    res.allow == true
}
