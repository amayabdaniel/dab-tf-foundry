.PHONY: fmt validate modules-validate components-validate modules-test test tg-validate-dev clean

fmt:
	terraform fmt -recursive .

validate: modules-validate components-validate

modules-validate:
	@for dir in modules/*/; do \
		echo "==> Validating $$dir"; \
		(cd $$dir && terraform init -backend=false > /dev/null 2>&1 && terraform validate) || exit 1; \
	done

components-validate:
	@for dir in live/_components/*/; do \
		echo "==> Validating $$dir"; \
		(cd $$dir && terraform init -backend=false > /dev/null 2>&1 && terraform validate) || exit 1; \
	done

# modules-test fails on SKIPPED run blocks, not only on failed ones.
#
# Measured on Terraform v1.14.7 (2026-12-14), because the rule usually quoted
# -- "terraform test stops at the first failure, so split independent claims
# into separate files" -- is only half true, and the half that gets quoted is
# the wrong one. Within a single .tftest.hcl:
#
#   - a failed ASSERTION does not stop the file. Forcing run block 4 of
#     modules/container (11 blocks) to fail an assertion gave
#     "Failure! 10 passed, 1 failed" -- every later block still ran.
#   - an ERROR does stop it. Changing that same block to reference an
#     unsupported attribute gave "Failure! 3 passed, 1 failed, 7 skipped".
#
# So the one-file-per-module layout here is fine and nothing needs splitting.
# What needs catching is the second line: seven claims silently stopped being
# checked, and "3 passed, 1 failed, 7 skipped" reads like a mostly-working
# suite. A skipped assertion is not a passing one.
modules-test:
	@rc=0; for dir in modules/*/; do \
		echo "==> Testing $$dir"; \
		out=$$(cd $$dir && terraform init -backend=false > /dev/null 2>&1 && terraform test 2>&1); \
		if [ $$? -ne 0 ]; then rc=1; fi; \
		printf '%s\n' "$$out"; \
		if printf '%s' "$$out" | grep -qE '[0-9]+ skipped'; then \
			echo "    !! $$dir: run blocks were SKIPPED -- they did not pass, they did not run."; \
			echo "       An error, not an assertion failure, aborts the rest of a file."; \
			rc=1; \
		fi; \
	done; \
	exit $$rc

test: validate modules-test

tg-validate-dev:
	cd live/dev && terragrunt run-all validate --terragrunt-non-interactive

clean:
	find . -type d -name ".terraform" -exec rm -rf {} + 2>/dev/null || true
	find . -type d -name ".terragrunt-cache" -exec rm -rf {} + 2>/dev/null || true
	find . -name ".terraform.lock.hcl" -delete 2>/dev/null || true
	find . -name "*.zip" -path "*/build/*" -delete 2>/dev/null || true
