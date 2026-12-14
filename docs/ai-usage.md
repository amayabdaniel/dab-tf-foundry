# AI Usage Summary

## How AI Was Used

AI (Claude) was used as a development accelerator for this project. Specifically:

### Scaffolding
- Initial module structure and file layout
- Boilerplate Terraform resource definitions
- Variable declarations with types, defaults, and validation blocks
- Output definitions

### Documentation
- Architecture diagram (Mermaid syntax)
- Design document structure and content
- Migration plan framework
- Operations and guardrails documentation

### Code Generation
- IAM policy documents
- CloudWatch alarm configurations
- Security group rules
- ECS task definition JSON encoding
- Lambda event source mapping configuration

## What Was Manually Reviewed and Validated

- **Module boundaries and design decisions**: The taxonomy (foundation → capability → workload → composition) was a deliberate architectural choice, not generated output.
- **Security posture**: IAM policies were reviewed for least-privilege compliance. Encryption settings, network isolation, and secrets handling were validated against AWS best practices.
- **Variable interfaces**: Input/output contracts between modules were designed for usability and reviewed for completeness.
- **Terraform correctness**: All module references, resource attribute names, and provider features were validated against Terraform AWS provider documentation.
- **Operational guardrails**: Alarm thresholds, autoscaling parameters, and deployment safety settings were reviewed for production-readiness.
- **Example compositions**: The three example services were reviewed to ensure they compose modules correctly and represent realistic workload patterns.

## Risks of AI-Generated IaC

1. **Stale provider knowledge**: AI models may reference deprecated resource attributes or miss new provider features. All resources were checked against AWS provider ~> 6.0 documentation.
2. **Subtle misconfiguration**: AI can produce syntactically valid but semantically incorrect Terraform (e.g., wrong IAM action names, incorrect metric namespaces). IAM actions and CloudWatch metric names were cross-referenced.
3. **Security blind spots**: AI may not flag missing security controls. The security model was explicitly designed and reviewed rather than relying on generated defaults.
4. **Over-engineering**: AI tends to add unnecessary complexity. The modules were trimmed to include only what is needed for the stated requirements.

## How Correctness Was Checked

- `terraform fmt -recursive` for formatting consistency
- `terraform validate` for syntax and reference correctness (all 6 modules and 3 components)
- **Native Terraform tests** (`terraform test`) for all 6 modules using `mock_provider`, covering:
  - Variable validation rules (rejecting invalid names, environments, CPU values, timeout ranges)
  - Plan-level assertions (verifying resource naming conventions, attribute values)
  - Preventive guardrails (rejecting an RDS instance class outside the allowed list at plan time)
  - Tests run without AWS credentials using mock providers
  - **47 run blocks across the 6 modules**, all passing (container 11, database 9,
    function 9, observability 7, guardrails 6, queue 5) — measured 2026-12-14
- CI/CD pipeline (`.github/workflows/terraform.yml`) runs both validation and tests in matrix strategy
- Manual review of all IAM policy documents

### What `terraform test` actually does on a failure (measured, v1.14.7)

Worth writing down because the widely-repeated rule — *"`terraform test` stops at
the first failing run block, so put independent claims in separate files"* — is
only half right, and the half usually quoted is the wrong one. Measured on
2026-12-14 against `modules/container`, which has 11 run blocks in one file:

| injected into run block 4 | result |
|---|---|
| a failing **assertion** (`name == "FORCED-FAILURE"`) | `Failure! 10 passed, 1 failed` — every later block still ran |
| an **error** (reference to an unsupported attribute) | `Failure! 3 passed, 1 failed, 7 skipped` |

So the one-file-per-module layout is fine and nothing needs splitting; an
assertion that fails does not cost coverage. An *error* does, and it costs it
silently: `3 passed, 1 failed, 7 skipped` reads like a suite that mostly works,
when seven claims simply were not evaluated. `terraform test` exits 1 either way,
so the exit code cannot distinguish them.

`make modules-test` therefore greps each module's summary for `skipped` and fails
with an explicit line naming the module. A skipped assertion is not a passing one.
- Cross-reference of AWS resource attributes against provider documentation
- Review of module input/output contracts for consistency across compositions
