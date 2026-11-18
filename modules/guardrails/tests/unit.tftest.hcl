# ------------------------------------------------------------------------------
# Unit tests for guardrails module — variable validation & plan assertions
# ------------------------------------------------------------------------------

mock_provider "aws" {
  override_data {
    target = data.aws_iam_policy_document.permissions_boundary
    values = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}

variables {
  environment   = "dev"
  alarm_actions = []
}

run "reject_invalid_environment" {
  command = plan

  variables {
    environment = "test"
  }

  expect_failures = [var.environment]
}

run "valid_configuration_creates_boundary" {
  command = plan

  assert {
    condition     = aws_iam_policy.permissions_boundary.name == "foundry-guardrails-dev-boundary"
    error_message = "Permissions boundary must follow foundry-guardrails-{env}-boundary pattern."
  }
}

run "valid_configuration_creates_budget" {
  command = plan

  assert {
    condition     = aws_budgets_budget.environment.name == "foundry-guardrails-dev-monthly"
    error_message = "Budget must follow foundry-guardrails-{env}-monthly pattern."
  }
}

# Positive tests on non-default environment allowlist members — narrowing
# `contains(["dev", "staging", "prod"], var.environment)` to
# `var.environment == "dev"` would pass every rejection test and the two
# `valid_configuration_creates_*` tests while silently rejecting staging
# and prod. Guardrails is the one module whose job IS to enforce per-env
# policy, so an env validation that doesn't admit staging or prod is
# especially insidious — the budget and permissions boundary would stop
# shipping to the envs they were written for.
# feedback_positive_test_non_default_allowlist (2026-11-17).

run "accepts_staging_environment" {
  command = plan

  variables {
    environment = "staging"
  }

  assert {
    condition     = aws_budgets_budget.environment.name == "foundry-guardrails-staging-monthly"
    error_message = "staging must be accepted by the environment allowlist."
  }
}

run "accepts_prod_environment" {
  command = plan

  variables {
    environment = "prod"
  }

  assert {
    condition     = aws_budgets_budget.environment.name == "foundry-guardrails-prod-monthly"
    error_message = "prod must be accepted by the environment allowlist."
  }
}

# The policy has to be able to leave the module. Before this output existed,
# allowed_instance_types was declared, read by nothing and exported nowhere —
# a guardrail no caller could enforce.
run "publishes_allowed_instance_types_for_downstream_enforcement" {
  command = plan

  variables {
    allowed_instance_types = ["db.t4g.micro", "db.r6g.large"]
  }

  assert {
    condition     = output.allowed_instance_types == tolist(["db.t4g.micro", "db.r6g.large"])
    error_message = "guardrails must publish allowed_instance_types unchanged so the database module can enforce it"
  }
}
