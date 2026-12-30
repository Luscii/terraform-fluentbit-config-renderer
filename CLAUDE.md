# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Terraform module for rendering Fluent Bit configurations, following Luscii conventions. It creates no resources and does not use the CloudPosse label module. Every full release is published to our private registry as `registry.connectstudios.com/luscii/config-renderer/fluentbit`, NOT to the public Terraform Registry. `skill/` is part of it: assistants read it over MCP.

## Commands

```bash
# Format
terraform fmt -recursive

# Validate (requires init first)
terraform init
terraform validate

# Test (needs Terraform 1.6 or later)
terraform test
terraform test -verbose
terraform test -filter=tests/validation.tftest.hcl # without -filter= it runs all files

# Test the rendered config in real Fluent Bit containers (needs Docker and jq)
./scripts/test-runtime.sh
./scripts/test-runtime.sh multiline-java

# Check the examples
./scripts/validate-examples.sh

# Check the skill against the module and Fluent Bit (needs Docker and Python 3.11)
./scripts/validate-skill.py

# Lint
tflint --init && tflint

# Security scan
checkov -d . --config-file ./.checkov-config.yml

# Generate docs (injected into README.md between TF_DOCS markers)
terraform-docs markdown . --output-file README.md

# Run all checks at once
pre-commit run --all-files
```

## Constitution (NON-NEGOTIABLE)

See `.specify/memory/constitution.md` for full details. These principles govern all work:

1. **Test-First Imperative**: Write tests FIRST, get user approval, confirm they FAIL (Red), only then implement (Green), then Refactor. No exceptions.
2. **Simplicity and Anti-Abstraction**: Maximum 3 projects (root + up to 2 nested modules). Additional projects require documented justification. YAGNI applies.
3. **Validate and Format**: `terraform fmt`, `terraform validate`, and all pre-commit hooks MUST pass before any change is considered complete.
4. **Examples**: Keep a basic and a complete example in `examples/`, in sync with the variables.
5. **Self-Documenting Variables**: Typed objects with named attributes, a description, and `validation` blocks.
6. **Runtime Configuration Validation**: Both formats MUST work in Fluent Bit. `./scripts/test-runtime.sh` checks that, locally and in CI.

## Development Workflow

1. Write `.tftest.hcl` tests in `tests/` covering intended behavior
2. Get user approval on test design
3. Run `terraform test` — confirm tests fail (Red phase)
4. Implement minimum code to pass tests (Green phase)
5. Refactor while tests stay green
6. Run `./scripts/test-runtime.sh` and `./scripts/validate-examples.sh`
7. Run `pre-commit run --all-files`
8. Commit using Conventional Commits (`feat:`, `fix:`, `chore:`, append `!` for breaking changes)

## Terraform Conventions

- **Indentation**: 2 spaces, align `=` signs within blocks
- **Variable order**: `context` variable first in `variables.tf`, then alphabetical
- **Output order**: Alphabetical in `outputs.tf`
- **Resource naming**: Use `this` for the module's primary resource; descriptive names for supporting resources (never repeat the resource type in the identifier)
- **File splitting**: Separate files by resource type using kebab-case (`security-group.tf`, `iam-role-policies.tf`)
- **HCL objects**: Single-line objects use commas; multi-line objects omit commas
- **Label module**: `cloudposse/label/null` is for modules that create resources, so not for this one
- **Module sourcing priority**: Luscii GitHub modules > Official HashiCorp providers > Third-party (last resort)

## Testing Patterns

- **Unit tests**: `command = plan` with `mock_provider` blocks — no real infrastructure
- **Integration tests**: `command = apply` with real providers
- **Validation tests**: Test input constraints with `expect_failures`
- **File naming**: `basic.tftest.hcl`, `unit.tftest.hcl`, `integration.tftest.hcl`, `validation.tftest.hcl`
- **Assertions**: Always include actual values in error messages (`"Expected X, got ${actual}"`)
- **Helper modules**: Place in `tests/setup/` and `tests/final/`

## Key Files

- `.github/instructions/*.instructions.md` — Detailed coding standards (auto-applied by file pattern)
- `.github/agents/*.md` — Specialized AI agent definitions for the TDD workflow
- `.github/skills/**/SKILL.md` - A library of reference materials you look up for specific information
- `.specify/memory/constitution.md` — Project constitution with non-negotiable principles
- `.pre-commit-config.yaml` — All validation hooks
- `.checkov-config.yml` — Security scan configuration (skips: `CKV_TF_1`, `CKV_TF_2`, `CKV_AWS_260`, `CKV2_GHA_1`)
- `.terraform-docs.yml` — Documentation generation config (inject mode into README.md)

## Language

All code, comments, documentation, and commit messages MUST be in English.

## Active Technologies
- HCL (Terraform >= 1.3.2), pure rendering module, no external dependencies (001-fluentbit-config-renderer)

## Recent Changes
- 001-fluentbit-config-renderer: Added HCL (Terraform >= 1.3.2) pure rendering module
