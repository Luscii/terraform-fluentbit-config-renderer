# Tasks: A Skill for AI Assistants

**Input**: [spec.md](./spec.md), [plan.md](./plan.md),
[docs-coverage.md](./docs-coverage.md)

`[P]` tasks can run at the same time. `[US1]` to `[US4]` point to the user
stories in the spec.

## Phase 1: Checks (before any text of the skill)

- [x] T001 [US4] Write `scripts/validate-skill.py`
- [x] T002 [US4] Write `tests/skill/test_validate_skill.py`: a small correct skill passes, and one mistake for each check fails (SC-004)
- [x] T003 [US2] Write `tests/skill/warnings.toml` and confirm every case in Fluent Bit 4.2.2 and 5.2.2 (FR-006)
- [x] T004 [US2] [US3] Write `tests/skill/trial.toml` with the 12 tasks, and prove its grading with a good and a bad answer
- [x] T005 Confirm that the checks fail without a skill
- [x] T006 Approval of the checks by the user (Principle I)

**Checkpoint**: nothing in `skill/` before T006.

## Phase 2: The skill

- [x] T007 [US2] Write `skill/SKILL.md`
- [x] T008 [P] [US2] Write `inputs.md`, `parsers.md` and `filters.md`
- [x] T009 [P] [US2] Write `processors-and-routes.md` and `outputs.md`
- [x] T010 [P] [US2] Write `delivery.md` and `ecs.md`
- [x] T011 [US3] Write `troubleshooting.md`
- [x] T012 All checks pass

## Phase 3: Is it useful?

- [x] T013 Run the 12 tasks without the skill, as the baseline
- [x] T014 Run them with only the skill, and improve it until SC-001 is met
- [x] T015 Record both results in `trial-results.md`

## Phase 4: Publishing

- [x] T016 [US1] Add `.gitattributes`, and compare the archive's contents with FR-015
- [x] T017 [US4] Add the skill's job to `validate.yml`
- [x] T018 [US1] Let `release.yml` validate and publish, like the presets module
- [x] T019 [US1] Update the README
- [x] T020 `pre-commit run --all-files` passes
- [ ] T021 After the first release, which the user makes: read the skill over MCP (SC-006)
