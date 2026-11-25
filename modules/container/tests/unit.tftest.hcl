# ------------------------------------------------------------------------------
# Unit tests for container module — variable validation & plan assertions
# ------------------------------------------------------------------------------

mock_provider "aws" {
  override_data {
    target = data.aws_iam_policy_document.ecs_assume
    values = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Principal\":{\"Service\":\"ecs-tasks.amazonaws.com\"},\"Action\":\"sts:AssumeRole\"}]}" }
  }
  override_data {
    target = data.aws_iam_policy_document.execution_secrets
    values = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  override_data {
    target = data.aws_iam_policy_document.ecs_exec
    values = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  override_data {
    target = data.aws_iam_policy_document.additional
    values = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  override_data {
    target = data.aws_region.current
    values = { id = "us-east-1" }
  }
}

# Shared valid defaults for all required variables
variables {
  service_name    = "test-svc"
  environment     = "dev"
  cluster_arn     = "arn:aws:ecs:us-east-1:123456789012:cluster/main"
  vpc_id          = "vpc-0123456789abcdef0"
  subnet_ids      = ["subnet-0123456789abcdef0"]
  container_image = "123456789012.dkr.ecr.us-east-1.amazonaws.com/app:latest"
}

run "reject_uppercase_service_name" {
  command = plan

  variables {
    service_name = "MyService"
  }

  expect_failures = [var.service_name]
}

run "reject_invalid_environment" {
  command = plan

  variables {
    environment = "test"
  }

  expect_failures = [var.environment]
}

run "reject_invalid_cpu" {
  command = plan

  variables {
    cpu = 999
  }

  expect_failures = [var.cpu]
}

run "valid_worker_creates_ecs_service" {
  command = plan

  assert {
    condition     = aws_ecs_service.this.name == "test-svc-dev"
    error_message = "ECS service name must follow {service}-{env} pattern."
  }

  assert {
    condition     = aws_cloudwatch_log_group.this.name == "/ecs/test-svc-dev"
    error_message = "Log group must follow /ecs/{service}-{env} pattern."
  }

  assert {
    condition     = aws_ecs_task_definition.this.cpu == "256"
    error_message = "Default CPU must be 256."
  }
}

run "valid_api_with_load_balancer" {
  command = plan

  variables {
    enable_load_balancer   = true
    listener_arn           = "arn:aws:elasticloadbalancing:us-east-1:123456789012:listener/app/main/1234567890123456/1234567890123456"
    listener_rule_priority = 100
    path_patterns          = ["/api/v1/*"]
    alb_security_group_id  = "sg-0abc123def456ghij"
  }

  assert {
    condition     = aws_lb_target_group.this[0].port == 8080
    error_message = "Target group port must match default container_port."
  }

  # The container-port SG ingress rule must reference the ALB SG, NOT 0.0.0.0/0.
  # Pre-fix the rule was `cidr_ipv4 = "0.0.0.0/0"`, letting anything with pod
  # network reachability bypass the ALB. This assertion pins the new shape.
  assert {
    condition     = aws_vpc_security_group_ingress_rule.container_port[0].referenced_security_group_id == "sg-0abc123def456ghij"
    error_message = "container-port ingress must reference the ALB SG (not 0.0.0.0/0) so the ALB is the only path to the task."
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.container_port[0].cidr_ipv4 == null
    error_message = "container-port ingress must NOT set cidr_ipv4 — that would re-open the 0.0.0.0/0 hole."
  }
}

# Positive tests on non-default allowlist members. The environment and cpu
# validations both use `contains(ALLOWLIST, var.x)` with the test file's
# default for the positive path. Narrowing either to `var.x == DEFAULT`
# would pass every rejection test above (invalid values still rejected)
# AND the existing `valid_*` tests (default survives the narrowing), while
# silently rejecting staging, prod, and every non-256 CPU value. Only
# positive tests on non-default members catch that mutation class.
# feedback_positive_test_non_default_allowlist (2026-11-17).

run "accepts_staging_environment" {
  command = plan

  variables {
    environment = "staging"
  }

  assert {
    condition     = aws_ecs_service.this.name == "test-svc-staging"
    error_message = "staging must be accepted by the environment allowlist; a narrowed-to-dev validation would reject it here."
  }
}

run "accepts_prod_environment" {
  command = plan

  variables {
    environment = "prod"
  }

  assert {
    condition     = aws_ecs_service.this.name == "test-svc-prod"
    error_message = "prod must be accepted by the environment allowlist."
  }
}

run "accepts_cpu_512_non_default" {
  command = plan

  variables {
    cpu = 512
  }

  assert {
    condition     = aws_ecs_task_definition.this.cpu == "512"
    error_message = "cpu=512 must be accepted; a narrowed-to-256 validation would reject it here."
  }
}

run "accepts_cpu_4096_non_default" {
  command = plan

  variables {
    cpu    = 4096
    memory = 8192
  }

  assert {
    condition     = aws_ecs_task_definition.this.cpu == "4096"
    error_message = "cpu=4096 must be accepted; two positive tests force an over-narrow mutation to include N-1 ORs to pass."
  }
}

# The container-port ingress precondition at main.tf:160 is a two-conjunct
# guard: `var.alb_security_group_id != null && var.alb_security_group_id != ""`.
# Pre-this-commit only the null branch was pinned (reject_*_without_*, below,
# omits the variable — null). Deleting `&& var.alb_security_group_id != ""`
# left the suite green while an operator passing "" shipped an ingress rule
# referencing an empty SG id on the one rule whose job is making the ALB the
# only path to the task. Two run blocks now, grouped as the two-conjunct pair.
# Under a single-conjunct mutation terraform test halts at the first failure
# in the file; adjacency makes "the other conjunct's probe is right there"
# legible without a cross-file matrix, and the sibling at line ~95
# (valid_api_with_load_balancer, real SG id) stays GREEN under either
# mutation — that is the deliberately-green default-value sibling.

run "reject_load_balancer_without_alb_sg" {
  command = plan

  variables {
    enable_load_balancer   = true
    listener_arn           = "arn:aws:elasticloadbalancing:us-east-1:123456789012:listener/app/main/1234567890123456/1234567890123456"
    listener_rule_priority = 100
    path_patterns          = ["/api/v1/*"]
    # alb_security_group_id deliberately unset — pins the `!= null` conjunct.
  }

  expect_failures = [
    aws_vpc_security_group_ingress_rule.container_port,
  ]
}

run "reject_load_balancer_with_empty_alb_sg" {
  command = plan

  variables {
    enable_load_balancer   = true
    listener_arn           = "arn:aws:elasticloadbalancing:us-east-1:123456789012:listener/app/main/1234567890123456/1234567890123456"
    listener_rule_priority = 100
    path_patterns          = ["/api/v1/*"]
    alb_security_group_id  = "" # pins the `!= ""` conjunct.
  }

  expect_failures = [
    aws_vpc_security_group_ingress_rule.container_port,
  ]
}
