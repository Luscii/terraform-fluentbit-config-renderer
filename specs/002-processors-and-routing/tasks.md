# Tasks: Processors and Conditional Routing

**Input**: [spec.md](./spec.md), [plan.md](./plan.md),
[contracts/terraform-interface.md](./contracts/terraform-interface.md)

`[P]` tasks can run at the same time. `[US1]` to `[US3]` point to the user
stories in the spec.

## Phase 1: Tests (before any implementation)

- [x] T001 Let `scripts/test-runtime.sh` run YAML-only cases and compare several outputs
- [x] T002 [P] [US1] Write `tests/processors.tftest.hcl`
- [x] T003 [P] [US2] Write `tests/routes.tftest.hcl`
- [x] T004 [P] [US1] Write runtime cases `processors` and `processor-lua`
- [x] T005 [P] [US2] Write runtime cases `routes`, `routes-one-output` and `routes-and-tags`
- [x] T006 [P] [US3] Write runtime case `conditional-processor`
- [x] T007 Check the expected records of T004 to T006 in Fluent Bit 4.2.2 and 5.2.2 with handmade YAML
- [x] T008 Confirm that every new test fails, each in a file of its own, because Terraform skips the rest of a file after a missing expected failure
- [x] T009 Approval of the tests by the user (Principle I), given on 2026-12-30

**Checkpoint**: nothing in `variables.tf`, `locals.tf` or `outputs.tf` changes before T009.

## Phase 2: Processors (US1, US3)

- [x] T010 [US1] Add `processors` to `inputs` and `outputs_` in `variables.tf`, with the checks for FR-002
- [x] T011 [US3] Add `condition` to processors, with the checks for FR-004 and FR-005
- [x] T012 [US1] Render processors in `locals.tf` and make the classic outputs `null` in `outputs.tf`
- [x] T013 `tests/processors.tftest.hcl` and the three processor cases pass

**Checkpoint**: processors work without routes.

## Phase 3: Routes (US2)

- [x] T014 [US2] Add `routes` to `inputs`, with the checks for FR-005, FR-006 and FR-007
- [x] T015 [US2] Render routes in `locals.tf`
- [x] T016 [US2] Add the preconditions for FR-006, FR-008 and FR-009 to `yaml_config`
- [x] T017 `tests/routes.tftest.hcl` and the three route cases pass

## Phase 4: Proof

- [x] T018 Switch off each new check in turn: exactly the tests for that check must fail
- [x] T019 [P] All tests pass on Terraform 1.6 (the first version with `terraform test`), and the module renders on 1.3.2
- [x] T020 [P] All tests of spec 001 pass without changes (SC-004)

## Phase 5: Example and Documentation

- [x] T021 Add `examples/routing` and include it in `scripts/validate-examples.sh`
- [x] T022 Update the variable and output descriptions (FR-010, FR-011) and the README
- [x] T023 `pre-commit run --all-files` passes

## Phase 6: Outputs in two routes

Found while testing the warnings of spec 003.

- [x] T024 `tests/routes.tftest.hcl` rejects an output in two routes of one input, and failed before T025
- [x] T025 Add the check for FR-006 to `inputs`, and describe the alternative in the README
- [x] T026 The case `routes-to-two-outputs` shows that the alternative loses nothing, also with two inputs

## Phase 7: Number comparisons in processor conditions

Found while testing the warnings of spec 003.

- [x] T027 `tests/processors.tftest.hcl` and the case `conditional-processor-numbers` cover `gt`, `gte`, `lt` and `lte`, and failed before T028
- [x] T028 Render these numbers with a decimal point and without quotes (FR-011)

## Phase 8: Routes on the wrong input

Found in the review of the pull request.

- [x] T029 `tests/routes.tftest.hcl` rejects an input with routes that 4.2.2 can confuse with another one, and the case `routes-and-tags` has the input with routes last; both failed before T030
- [x] T030 Add the check for FR-006 to `inputs`, and describe the alias in the README
- [x] T031 `tests/routes.tftest.hcl` rejects an alias of an input or output that is empty or has spaces around it; each failed without T032
- [x] T032 Add that check to `inputs` and `outputs_` (FR-006)
- [x] T033 `tests/routes.tftest.hcl` rejects a `${VAR}` in an alias when an input has routes, and accepts it without routes; each failed without T034
- [x] T034 Add that check to `yaml_config` (FR-006)
- [x] T035 `tests/processors.tftest.hcl` and `tests/routes.tftest.hcl` reject an empty name of a processor or route; each failed without T036
- [x] T036 Add those checks to `inputs` and `outputs_` (FR-002, FR-006)
- [x] T037 `tests/routes.tftest.hcl` accepts an output with its own `match` that no route names, and the case `routes-and-filters` shows what filters do with routed records; both failed before T038
- [x] T038 Allow such an output (FR-008), and describe the tag that filters see (FR-010)
- [x] T039 Four tests for null in a list, in `tests/processors.tftest.hcl` and `tests/routes.tftest.hcl`; all failed before T040
- [x] T040 Reject null in `values` of a condition and in `outputs` of a route: Fluent Bit doesn't start with it, or no output has that name (FR-005, FR-006)
