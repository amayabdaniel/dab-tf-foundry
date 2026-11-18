# ------------------------------------------------------------------------------
# Unit tests for queue module — variable validation & plan assertions
# ------------------------------------------------------------------------------

mock_provider "aws" {}

variables {
  queue_name  = "test-queue"
  environment = "dev"
}

run "reject_uppercase_queue_name" {
  command = plan

  variables {
    queue_name = "InvalidUpper"
  }

  expect_failures = [var.queue_name]
}

run "reject_invalid_environment" {
  command = plan

  variables {
    environment = "test"
  }

  expect_failures = [var.environment]
}

run "valid_configuration_creates_queue_and_dlq" {
  command = plan

  assert {
    condition     = aws_sqs_queue.this.name == "test-queue-dev"
    error_message = "Queue name must follow {name}-{env} pattern."
  }

  assert {
    condition     = aws_sqs_queue.dlq.name == "test-queue-dev-dlq"
    error_message = "DLQ name must follow {name}-{env}-dlq pattern."
  }
}

# Positive tests on non-default environment allowlist members — narrowing
# the validation to `var.environment == "dev"` would pass every test above
# while silently rejecting staging and prod. The queue module is part of
# the DRY env promotion story (same terragrunt.hcl, different env.hcl), so
# a validation that silently rejects a target env defeats the point.
# feedback_positive_test_non_default_allowlist (2026-11-17).
run "accepts_staging_environment" {
  command = plan

  variables {
    environment = "staging"
  }

  assert {
    condition     = aws_sqs_queue.this.name == "test-queue-staging"
    error_message = "staging must be accepted by the environment allowlist."
  }
}

run "accepts_prod_environment" {
  command = plan

  variables {
    environment = "prod"
  }

  assert {
    condition     = aws_sqs_queue.this.name == "test-queue-prod"
    error_message = "prod must be accepted by the environment allowlist."
  }
}
