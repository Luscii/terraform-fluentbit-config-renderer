# Implementation Plan: A Skill for AI Assistants

**Branch**: `003-module-skill` | **Date**: 2026-12-30 | **Spec**: [spec.md](./spec.md)

## Summary

`skill/` gets a `SKILL.md` and eight references. One script checks them
against the registry's rules, the module and two real Fluent Bit
versions. The release workflow publishes the module, so that assistants
can read the skill over MCP.

## Technical Context

**Language/Version**: Markdown; Python 3.11 or later for the checker,
with its standard library only
**Dependencies**: Terraform, Docker
**Testing**: `scripts/validate-skill.py`, and tests of that script itself
**Compatibility**: The module's inputs and outputs don't change

## Design Decisions

1. **The checker is written in Python.** It reads Markdown, TOML and
   JSON. In shell, that would need more tools and be harder to read. The
   GitHub runners have Python.
2. **The skill's own formatting tells the checker what to do**, so
   nothing has to be registered twice:

   | In the skill | The checker |
   |---|---|
   | ` ```hcl ` | Renders it with the module and starts it in both versions. It is a whole `module` block, or only some inputs, such as `filters = [...]`; then the checker adds an input and an output |
   | ` ```hcl 5.x ` | The same, only in the newer version |
   | ` ```hcl wrong ` | Doesn't start it. The warning tests cover these |
   | ` ```hcl other ` | Terraform for something else, such as an S3 bucket. Only checks the formatting |
   | A heading `` ## `tail` `` with a table `Setting`, `Default` | Compares it with that plugin in `fluent-bit -J` |
   | A table `Input setting`, `Filter setting` or `Output setting` | The setting has to exist for at least one plugin of that kind |
   | A table `Service setting` | Starts 5.2.2 with it, which reports unknown ones |
   | `` `name` (5.1+) `` | Must exist in the newer version and **not** in 4.2.2 |

   It prints how many examples and settings it checked, and how many it
   skipped, so a table with a wrong heading doesn't go unnoticed.
3. **All examples are rendered in one `terraform apply`**, each as a
   module of its own. That is one start of Terraform instead of dozens.
4. **The containers have no network.** An example with CloudWatch or S3
   can start, but can't send anything. Errors about connections and
   credentials are therefore expected; every other error fails the
   check.
5. **Warnings are tests.** `tests/skill/warnings.toml` has one case for
   each: the module's inputs, the log lines, and what Fluent Bit does
   with them. Each case names the file that has to warn about it. A
   warning that a new version makes untrue then fails in CI.
6. **The two versions stay in one place**, `scripts/test-runtime.sh`. The
   checker reads them from there.
7. **The assistant trial isn't part of CI**, because it costs assistant
   runs and its results vary. Its grading is automatic for the six
   configurations: the checker replaces every destination by a file and
   compares the records.

## Constitution Check

| Principle | Result |
|---|---|
| I. Test first | The checker, the warnings and the trial are written first. The skill waits for approval |
| II. Simplicity | One script, no packages, no change to the module |
| III. Validate and format | `pre-commit run --all-files` at the end of every phase |
| IV. Examples | The existing examples stay. Examples in the skill are checked in the same way |
| V. Self-documenting variables | No change |
| VI. Runtime validation | Every example starts in both versions |

## Files

```text
skill/SKILL.md                    new
skill/references/<8 files>.md     new
scripts/validate-skill.py         new
tests/skill/warnings.toml         new, one case for each warning
tests/skill/trial.toml            new, the 12 assistant tasks
tests/skill/answers/              new, example answers that prove the grading
tests/skill/test_validate_skill.py  new, tests of the checker
.gitattributes                    new, what the registry doesn't get
.github/workflows/validate.yml    a job for the skill
.github/workflows/release.yml     validation and publishing
README.md                         registry address, the skill
CLAUDE.md                         registry address, the check
```
