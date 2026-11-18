# ------------------------------------------------------------------------------
# Unit tests for observability module — variable validation
# ------------------------------------------------------------------------------

mock_provider "aws" {}

variables {
  service_name   = "test-svc"
  environment    = "dev"
  service_type   = "container"
  log_group_name = "/ecs/test-svc-dev"
}

run "reject_invalid_environment" {
  command = plan

  variables {
    environment = "test"
  }

  expect_failures = [var.environment]
}

run "reject_invalid_service_type" {
  command = plan

  variables {
    service_type = "server"
  }

  expect_failures = [var.service_type]
}

run "valid_configuration_creates_dashboard" {
  command = plan

  assert {
    condition     = aws_cloudwatch_dashboard.service.dashboard_name == "test-svc-dev"
    error_message = "Dashboard name must follow {service}-{env} pattern."
  }

  assert {
    condition     = aws_cloudwatch_log_metric_filter.errors.name == "test-svc-dev-log-errors"
    error_message = "Metric filter name must follow naming convention."
  }
}

# Positive tests on non-default allowlist members for BOTH contains()
# validations in this module (environment, service_type). Narrowing
# either to equality-with-default would pass every rejection test above
# AND `valid_configuration_creates_dashboard` while silently rejecting
# every other listed value.
# feedback_positive_test_non_default_allowlist (2026-11-17).

run "accepts_staging_environment" {
  command = plan

  variables {
    environment = "staging"
  }

  assert {
    condition     = aws_cloudwatch_dashboard.service.dashboard_name == "test-svc-staging"
    error_message = "staging must be accepted by the environment allowlist."
  }
}

run "accepts_prod_environment" {
  command = plan

  variables {
    environment = "prod"
  }

  assert {
    condition     = aws_cloudwatch_dashboard.service.dashboard_name == "test-svc-prod"
    error_message = "prod must be accepted by the environment allowlist."
  }
}

run "accepts_function_service_type" {
  command = plan

  variables {
    service_type = "function"
  }

  assert {
    condition     = aws_cloudwatch_dashboard.service.dashboard_name == "test-svc-dev"
    error_message = "service_type=function must be accepted by the allowlist; a narrowed-to-container validation would reject it here."
  }
}

run "accepts_worker_service_type" {
  command = plan

  variables {
    service_type = "worker"
  }

  assert {
    condition     = aws_cloudwatch_dashboard.service.dashboard_name == "test-svc-dev"
    error_message = "service_type=worker must be accepted; two positive tests force an over-narrow mutation to include N-1 ORs to pass."
  }
}
