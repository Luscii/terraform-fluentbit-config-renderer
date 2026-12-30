# Feature Specification: A Skill for AI Assistants

**Feature Branch**: `003-module-skill`
**Created**: 2026-12-30
**Status**: Draft
**Input**: User description: "Our terraform module registry supports skills that can be added to modules and can be retrieved through an MCP. Check the other modules and make sure we cover enough of the fluentbit docs to make the skill really useful."
**Builds on**: [002-processors-and-routing](../002-processors-and-routing/spec.md)

## Summary

Our Terraform registry gives AI assistants a module's skill over MCP:
Markdown files in the module's `skill/` folder. This spec adds one, and
publishes the module so that assistants can find it.

This module needs more than a list of inputs. Its inputs are thin: most
of what someone writes goes into `extra_properties`, and Terraform
can't check that. The knowledge that makes a configuration work is in
the Fluent Bit documentation, and that has three problems for our users:

- **It describes the newest version.** ECS runs 4.2.2. For the 51
  plugins we compared, the documentation lists 78 settings that 4.2.2
  doesn't have. One such setting is enough to keep the container from
  starting.
- **It doesn't stress what goes wrong without a message.** Most mistakes
  lose records silently.
- **It is large** (about 2 MB) and doesn't know this module.

So the skill has to answer: which plugin and settings do I need, do they
work in my version, how do I write that for this module, and what
silently goes wrong?

## What the Other Modules Do

We read the ten module skills in both organizations, and the registry's
own rules.

| Finding | What we take from it |
|---|---|
| All have `skill/SKILL.md`; four also have `references/` | Same layout. An assistant reads `SKILL.md` first and only the references it needs |
| The best ones (presets, Datadog, Lambda) have a full example, a table of inputs and "Mistakes to look for" | Same structure |
| The description says when to use the module **and when not** | Same. The assistant chooses a module by this text alone |
| Examples use the registry address and a version | Same |
| None is checked in CI or by a script | We test ours: a wrong example in a skill gets copied into every service |
| A `release.yml` job publishes each release; `.gitattributes` leaves development files out | We need both; this repository has neither |

Two of them touch this module:

- **`luscii/luscii-presets/fluentbit`** gives ready-made rules for the
  logs of PHP, Nginx, Envoy, .NET and Node.js.
- **`luscii/ecs-fargate-datadog-container-definitions/aws`** renders its
  own Fluent Bit files. For logs from Fargate to Datadog, that is the
  module to use.

## Verified Behavior

Tested on 2026-12-30 with Fluent Bit 4.2.2 (AWS for Fluent Bit 3.2.0)
and 5.2.2. These are examples of what the skill must warn about. During
the build, every other warning is tested in the same way.

| Situation | What happens |
|---|---|
| A setting that only exists in 5.x, on 4.2.2 | The container doesn't start. **A dry run on 4.2.2 says the configuration is fine** |
| A setting with a typo | The same; 5.2.2 does catch it in a dry run |
| A wrong value, such as `format: jsonlines` or `retry_limit: never` | Both versions log one line and use the default. The dry run passes |
| A `match` that fits no tag | Records are lost, no message |
| `tail` reads a line over 32 KB | It **stops reading that file**, and logs one error. With `skip_long_lines`, it only skips the line |
| The `parser` filter without `reserve_data` | The other fields of the record are lost, no message |
| `grep` with `regex` on a field that a record doesn't have | The record is dropped, no message |
| An environment variable that isn't set | Becomes empty, with a warning |
| A setting in `service` that doesn't exist | **4.2.2 ignores it without a message**; 5.2.2 logs a warning |
| Two routes of one input name the same output | **That output gets the records of only one route**; the rest disappear, no message. Two outputs with the same destination do work. The module now refuses the first |
| `grep` on a field that is a number, such as `status` after JSON | It never matches: `regex` drops every record, `exclude` keeps every record. No message |
| The built-in multiline parsers `java` and `python` | They start at the exception, so a log line and its stack trace become two records |
| `gt`, `gte`, `lt` or `lte` in the condition of a processor | **Fluent Bit compares with 0**, unless the number is written as `500.0`. In a route, they work. The module now writes it that way |
| A condition with `lt`, `neq` or `not_regex` on a field that a record doesn't have | It is true, so a route also takes lines that weren't parsed |
| **The presets module's outputs passed to this module** | Terraform accepts them, but drops every rule: `grep` without a pattern, `modify` without fields. No message |

`fluent-bit -J` prints every plugin and setting of a version. That lets
us check the skill's tables automatically. It doesn't print the settings
of `service`, so for those we start 5.2.2, which reports unknown ones.

## Clarifications

### Session 2026-12-30

- Q: Is publishing the module part of this spec? → A: Yes.
  Without it, no assistant can read the skill. Publishing happens with
  the first release, which you make yourself.
- Q: Which Fluent Bit version leads? → A: 4.2.2, because ECS runs
  it. Everything in the skill works there, unless it is marked with the
  version it needs.
- Q: How deep do we go for plugins that we don't use? → A: Three
  levels, see [docs-coverage.md](./docs-coverage.md). Fully for what
  fits our AWS and container setup, briefly for common destinations such
  as Loki and Splunk, and only a link for the rest.
- Q: Do we make the presets fit this module? → A: Not here. The
  skill warns about it and shows how to rewrite one rule. A conversion
  is a feature of its own, and belongs in the presets module.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Find the Module and Its Skill (Priority: P1)

As an engineer who works with an AI assistant, I want it to find this
module and read how to use it, so that it doesn't write Fluent Bit
configuration by hand.

**Why this priority**: Nothing else in this spec reaches anyone without
it.

**Independent Test**: Check the folder against the registry's rules
before a release. After the first release, ask for the skill over MCP.

**Acceptance Scenarios**:

1. **Given** a published release, **When** an assistant calls
   `list_modules`, **Then** it sees `luscii/config-renderer/fluentbit`,
   with a description that says when to use it and when not.
2. **Given** that release, **When** it calls `read_module_skill`,
   **Then** it gets `SKILL.md`, and each reference by its own name.
3. **Given** a pull request that breaks a rule of the registry, **When**
   CI runs, **Then** it fails and says why.
4. **Given** someone who wants logs from Fargate in Datadog, **When** the
   assistant reads the description, **Then** it chooses the Datadog
   module.

---

### User Story 2 - Write a Configuration That Works (Priority: P1)

As an engineer, I want the assistant to turn "send errors to CloudWatch
and everything to S3" into a correct module block, for the version that
I run.

**Independent Test**: Give an assistant only the skill and a task. Run
what it writes in Fluent Bit, and compare the records.

**Acceptance Scenarios**:

1. **Given** a task that uses fully covered plugins, **When** the
   assistant has only the skill, **Then** its module block passes
   `terraform plan`, Fluent Bit starts, and the right records come out.
2. **Given** a service on ECS with FireLens, **When** it asks for
   content-based routing, **Then** the assistant says that this needs
   YAML and that the AWS init image can't load it.
3. **Given** a task that needs a setting from 5.x, **When** the service
   runs 4.2.2, **Then** the assistant says so and doesn't use it.
4. **Given** a plugin that the skill only links to, **When** the
   assistant needs it, **Then** it reads the linked page and checks the
   settings against the version, instead of guessing.

---

### User Story 3 - Find Out Why Logs Are Missing (Priority: P2)

As an engineer whose logs don't arrive, I want the assistant to go from
the symptom to the likely causes, so that I don't have to know Fluent
Bit.

**Independent Test**: Give the assistant a broken configuration and only
the symptom, and check that it names the cause.

**Acceptance Scenarios**:

1. **Given** "nothing arrives", "some lines are missing", "the time is
   wrong", "the line isn't parsed" or "the container stops at the
   start", **When** the assistant looks it up, **Then** it finds the
   causes, and a way to check each one.
2. **Given** a `parser` filter without `reserve_data`, **When** the user
   says that fields are gone, **Then** the assistant finds that cause.
3. **Given** a review of a module block, **When** it contains one of the
   listed mistakes, **Then** the assistant reports it.

---

### User Story 4 - Keep the Skill Correct (Priority: P2)

As a maintainer, I want CI to fail when the skill no longer matches the
module or Fluent Bit, because assistants repeat whatever it says.

**Independent Test**: Break the skill in each way that is checked, and
see that CI fails.

**Acceptance Scenarios**:

1. **Given** an example that doesn't work any more, **When** CI runs,
   **Then** it fails and names the example.
2. **Given** a table with a setting that doesn't exist in the version it
   is listed for, or with another default, **When** CI runs, **Then** it
   fails and names the setting.
3. **Given** a new input or attribute that the skill doesn't mention,
   **When** CI runs, **Then** it fails.

### Edge Cases

- **A new Fluent Bit version.** The versions are named in one place. When
  someone changes them, CI shows which settings changed.
- **Settings that `fluent-bit -J` doesn't know,** such as `rdkafka.*` for
  Kafka, or the AWS image's own plugins (`cloudwatch`, `firehose`,
  `kinesis`). These are on a short list of exceptions, each with a reason.
- **An older version of the module.** The registry keeps the skill of
  each version, so the skill only describes its own.
- **A copy of the folder in another repository.** Links stay inside the
  folder or are full URLs, so it keeps working.

## Requirements *(mandatory)*

### Functional Requirements

**The files**

- **FR-001**: The skill MUST be in `skill/SKILL.md` and
  `skill/references/*.md`, and follow all rules of the registry: the name
  `luscii-config-renderer`, a description of at most 1024 characters, no
  other files, at most 64 KB per file, 256 KB and 20 files together.
- **FR-002**: `SKILL.md` MUST be enough for a simple configuration and
  for a review. It contains: when to use the module and when not, a full
  example, which output to use where, the inputs, how `extra_properties`
  works, the most important mistakes, and which reference answers which
  question. Its target is at most 12 KB.
- **FR-003**: There MUST be these references, each readable on its own:

  | File | Answers |
  |---|---|
  | `inputs.md` | Where do the logs come from? |
  | `parsers.md` | How do I parse lines, times and stack traces? |
  | `filters.md` | How do I change, drop or enrich records? |
  | `processors-and-routes.md` | How do I do that for one source, or route by content? |
  | `outputs.md` | Where do the logs go? |
  | `delivery.md` | What happens when the destination is slow or down? Buffers, limits, retries, TLS |
  | `ecs.md` | How do I run this on ECS? FireLens, tags, loading from S3, permissions, secrets |
  | `troubleshooting.md` | Why doesn't it work? Symptoms, causes and checks |

**The content**

- **FR-004**: The skill MUST cover the Fluent Bit documentation as set
  out in [docs-coverage.md](./docs-coverage.md). Every page of it has one
  of these levels:
  - **Full**: the settings that matter with their defaults, an example
    for this module, and what goes wrong.
  - **Brief**: what it is for, what is required, the main mistake, and a
    link.
  - **Link**: named, with a link.
  - **Out**: not mentioned, with the reason in the coverage file.
- **FR-005**: Every setting MUST work in 4.2.2, or say which version it
  needs.
- **FR-006**: Every warning about behavior MUST have been seen in a real
  Fluent Bit of both versions. What can't be tested without a cloud
  account MUST say that it comes from the documentation.
- **FR-007**: Mistakes MUST be ordered by damage: first those that lose
  records without a message, then those that stop the container, then the
  rest.
- **FR-008**: The skill MUST say when another module fits better: the
  Datadog module for logs from Fargate to Datadog. It MUST warn that the
  presets' outputs don't fit this module, and show how to rewrite a rule.
- **FR-009**: Passwords and keys MUST come from environment variables in
  every example. The skill MUST explain why: values in the module end up
  in Terraform's state and in the rendered file.
- **FR-010**: The text MUST be our own, not copied from the
  documentation.
- **FR-011**: The skill MUST tell the assistant what to do beyond its
  contents: read the linked page, and check the settings with
  `fluent-bit -J` in the version that the service runs.

**The checks**

- **FR-012**: `scripts/validate-skill.py` MUST check, locally and in CI:
  - the rules of the registry (FR-001) and all links inside the folder
  - every module example: `terraform apply`, and then a start in each
    Fluent Bit version that it is meant for
  - every plugin, setting and default in the tables, against
    `fluent-bit -J` of both versions
  - that every page that isn't "Out" in the coverage file is linked in
    the file it is assigned to
  - every warning in `tests/skill/warnings.toml`, in both versions
  - that every input and attribute of the module is mentioned
- **FR-013**: A failing check MUST fail the pull request, and name the
  file and the example or setting.

**Publishing**

- **FR-014**: Each full release MUST be published to the registry, after
  the validation has passed, in the same way as the presets module.
- **FR-015**: `.gitattributes` MUST leave out what users don't need:
  `.github`, `.specify`, `.vscode`, `specs`, `tests` and `CLAUDE.md`.
- **FR-016**: The README MUST use the registry address, and say that the
  skill exists.

### Out of Scope

- Changes to the module's inputs or outputs
- A conversion of the presets for this module
- Making the first release
- Fluent Bit as a DaemonSet on Kubernetes, beyond a brief mention
- Writing plugins, and installing Fluent Bit

## Success Criteria *(mandatory)*

- **SC-001**: An assistant that has only the skill does 12 tasks from
  the user stories: 6 configurations, 3 reviews and 3 cases of missing
  logs. All 6 configurations start in Fluent Bit and give the right
  records, and it finds the cause in all 6 other tasks. The same tasks
  without the skill are the baseline. Tasks and results are kept in this
  spec's folder.
- **SC-002**: No setting in the skill is wrong for the version it is
  listed for, according to `fluent-bit -J`.
- **SC-003**: Every page of the Fluent Bit documentation has a level in
  the coverage file.
- **SC-004**: Each check in FR-012 has been seen to fail on a deliberate
  mistake.
- **SC-005**: A simple question takes at most two files to answer:
  `SKILL.md` and one reference.
- **SC-006**: After the first release, `read_module_skill` returns the
  skill from the production registry.

## Assumptions

- The registry's rules are those of 2026-12-30. The registry checks them
  again when we publish, so a change there can't let a wrong skill in.
- The registry repository is in another organization and private, so our
  check repeats its rules instead of using its code.
- SC-001 costs assistant runs, so it is done by hand during the build and
  after large changes, not in CI.
