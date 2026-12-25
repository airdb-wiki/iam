# IAM 策略即代码样例（Policy Examples）

本目录配套 [17. 策略即代码（Policy-as-Code）实战](../docs/17-policy-as-code-and-dsl.md)，围绕同一个**多租户文档协作 + MFA 护栏 + AI Agent 委派**场景，提供三大主流授权引擎的完整策略与测试样例：

- **OpenFGA（ReBAC 图关系授权）**
  - 模型定义：[policies/openfga/model.fga](policies/openfga/model.fga)
  - 声明式测试用例：[policies/openfga/tests.yaml](policies/openfga/tests.yaml)（可使用 `fga model test --tests policies/openfga/tests.yaml` 运行）
- **AWS Cedar（强类型 RBAC + ABAC 策略）**
  - 策略集：[policies/cedar/policies.cedar](policies/cedar/policies.cedar)
  - Schema 定义：[policies/cedar/schema.cedarschema.json](policies/cedar/schema.cedarschema.json)
- **OPA（Open Policy Agent / Rego）**
  - 鉴权策略：[policies/opa/authz.rego](policies/opa/authz.rego)
  - 单元测试：[policies/opa/authz_test.rego](policies/opa/authz_test.rego)（可使用 `opa test policies/opa -v` 运行）
