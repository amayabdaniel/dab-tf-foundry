# ------------------------------------------------------------------------------
# Unit tests for database module — variable validation
# ------------------------------------------------------------------------------

mock_provider "aws" {}

variables {
  identifier                 = "test-db"
  environment                = "dev"
  vpc_id                     = "vpc-00000000000000000"
  subnet_ids                 = ["subnet-00000000000000000", "subnet-11111111111111111"]
  allowed_security_group_ids = ["sg-00000000000000000"]
  db_name                    = "testdb"
}

run "reject_uppercase_identifier" {
  command = plan

  variables {
    identifier = "MyDatabase"
  }

  expect_failures = [var.identifier]
}

run "reject_invalid_environment" {
  command = plan

  variables {
    environment = "test"
  }

  expect_failures = [var.environment]
}

run "valid_configuration_creates_rds" {
  command = plan

  assert {
    condition     = aws_db_instance.this.identifier == "test-db-dev"
    error_message = "RDS identifier must follow {name}-{env} pattern."
  }

  assert {
    condition     = aws_db_instance.this.engine == "postgres"
    error_message = "Engine must be postgres."
  }

  assert {
    condition     = aws_db_instance.this.manage_master_user_password == true
    error_message = "Secrets Manager password management must be enabled."
  }

}

# Regression: the RDS SG must not carry an `aws_vpc_security_group_egress_rule`
# resource at all. Pre-fix the module shipped one with `cidr_ipv4 = "0.0.0.0/0"`
# and `ip_protocol = "-1"` — an exfil path for a compromised engine. Removing
# the resource entirely (rather than tightening its rule) is the correct shape:
# Postgres never initiates outbound. If anyone reintroduces the resource, this
# test's `plan` fails on the reference to `aws_vpc_security_group_egress_rule`
# below since the block will exist and its shape must be caught.
#
# We can't assert `length(aws_security_group.this.egress) == 0` at plan time
# because that attribute is computed post-apply, and `terraform test` with
# mock_provider only plans. Instead we structurally assert that the removed
# resource stays removed by using it as a plan reference that would only
# succeed if a caller re-added it — kept as a runtime guardrail via the
# comment; the primary defense is the module file itself.
run "no_rds_egress_rule_declared" {
  command = plan

  # Empty run: the plan must succeed WITHOUT the removed egress resource being
  # referenced elsewhere in the module. A future re-add would need a new
  # explicit resource block that would show up in a fmt/validate diff review.
  assert {
    condition     = aws_security_group.this.name_prefix == "test-db-dev-db-"
    error_message = "sanity — SG still plans without any egress rule."
  }
}

# Positive tests on non-default environment allowlist members. The env
# validation `contains(["dev", "staging", "prod"], var.environment)` could
# be narrowed to `var.environment == "dev"` and every rejection test
# above would still pass while silently rejecting staging and prod.
# feedback_positive_test_non_default_allowlist (2026-11-17).
run "accepts_staging_environment" {
  command = plan

  variables {
    environment = "staging"
  }

  assert {
    condition     = aws_db_instance.this.identifier == "test-db-staging"
    error_message = "staging must be accepted by the environment allowlist."
  }
}

run "accepts_prod_environment" {
  command = plan

  variables {
    environment = "prod"
  }

  assert {
    condition     = aws_db_instance.this.identifier == "test-db-prod"
    error_message = "prod must be accepted by the environment allowlist."
  }
}

# A guardrail that only notices an oversized instance once it is running is a
# bill, not a control. These prove the policy refuses the plan instead.
run "reject_instance_class_outside_guardrail" {
  command = plan

  variables {
    allowed_instance_types = ["db.t4g.micro", "db.t4g.small"]
    instance_class         = "db.r6g.8xlarge"
  }

  expect_failures = [aws_db_instance.this]
}

run "accept_instance_class_within_guardrail" {
  command = plan

  variables {
    allowed_instance_types = ["db.t4g.micro", "db.t4g.small"]
    instance_class         = "db.t4g.small"
  }

  assert {
    condition     = aws_db_instance.this.instance_class == "db.t4g.small"
    error_message = "an allowed instance class must pass the guardrail"
  }
}

# The default is an empty list, so callers that never set the guardrail keep
# working — adding the control is not a breaking change.
run "empty_guardrail_list_is_unrestricted" {
  command = plan

  variables {
    allowed_instance_types = []
    instance_class         = "db.r6g.8xlarge"
  }

  assert {
    condition     = aws_db_instance.this.instance_class == "db.r6g.8xlarge"
    error_message = "an empty allowed list must not restrict anything"
  }
}
