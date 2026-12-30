# Feature Specification: Processors and Conditional Routing

**Feature Branch**: `002-processors-and-routing`
**Created**: 2026-12-30
**Status**: Draft
**Input**: User description: "YAML-only parts: processors and conditional routing"
**Builds on**: [001-fluentbit-config-renderer](../001-fluentbit-config-renderer/spec.md)

## Summary

Spec 001 renders everything that classic and YAML format have in
common. This spec adds two features that Fluent Bit only offers in
YAML:

- **Processors** change records inside one input or output, without
  tag matching. A processor can have a condition.
- **Conditional routing** sends each record to an output based on its
  content, for example errors to one place and the rest to another.

Fluent Bit reports few mistakes in these features. A wrong output name
or operator doesn't stop it: the records go to the wrong place or
disappear. Most of the value of this module is therefore in catching
those mistakes in `terraform plan`.

## Clarifications

### Session 2026-12-30

- Q: Do we build this now, although the services we checked (Vitals API
  and Luscii.Identity) can't load YAML on ECS yet? → A: Yes.
- Q: What happens to the classic outputs when these features are used?
  → A: `classic_config` and `classic_parsers_config` are `null`.
  Terraform evaluates every output, so an error there would make the
  features unusable, and leaving them out of the classic text would
  silently change what the configuration does.
- Q: Is a default route required? → A: Yes. To drop records on purpose,
  send the default route to a `null` output, so it is visible in the
  configuration.

## Verified Behavior

Tested on 2026-12-30 by sending records through Fluent Bit 4.2.2 (AWS
for Fluent Bit 3.2.0) and 5.2.2. The versions behave the same, except
where noted.

| Situation | What Fluent Bit does | Requirement |
|---|---|---|
| A filter changes or parses a field that a route uses | The route sees the record from before the filter | FR-010 |
| A processor on the input does the same | The route sees the changed record | FR-010 |
| A route names an output that doesn't exist | Logs a warning; the records go to the default route, or disappear without one | FR-006 |
| A route names a plugin that two outputs use | Sends to only one of them | FR-006 |
| Two outputs share the alias in a route | Sends to both | FR-006 |
| The alias in a route is also the plugin name of another output | **Sends to that other output** when it comes first | FR-006 |
| The alias in a route is also the name that Fluent Bit generates for another output: `<plugin>.<index>`, such as `stdout.0`, counted over all outputs | **Sends to that other output** when it comes first, and to both when it comes later | FR-006 |
| Two routes of one input name the same output | **Sends it the records of only one of them**; the others disappear, no message | FR-006 |
| Two inputs have a route to the same output | Sends the records of both | None needed |
| An input with routes has no alias, and another input has the same plugin | **4.2.2 gives the routes to the first of them that has none yet**, so both inputs can send to the wrong outputs; 5.2.2 does it right | FR-006 |
| An input with routes shares its alias with another input | The same | FR-006 |
| An input with routes has no alias, and capitals in its plugin name (`Tail`) | **4.2.2 finds no input**, logs a warning and ignores the routes; 5.2.2 does it right | FR-006 |
| The alias of an input or output is empty | Doesn't start | FR-006 |
| Two inputs have aliases that differ only in the spaces around them (`" app "` and `"app"`) | **4.2.2 gives the routes to the first of them**; 5.2.2 does it right | FR-006 |
| The alias of an output has spaces around it, and a route names it | Finds no output and logs a warning; the records go to the default route, or disappear without one | FR-006 |
| The alias of an input with routes has a `${VAR}` in it | **4.2.2 gives the routes to another input**; 5.2.2 does it right | FR-006 |
| The alias of an output has a `${VAR}` in it, and a route names it | Finds no output, as with spaces | FR-006 |
| The name of a route is empty | **Loses the records**, no message about the name | FR-006 |
| No route matches and there is no default route | Drops the record, no message | FR-007 |
| An output matches the tag, but no route of that input names it | Gets nothing from that input | FR-008 |
| A filter sends a routed record out again (`rewrite_tag`, `multiline`) | That record follows its tag, also to an output that no route names | FR-008 |
| A filter matches the tag of an input with routes | **Doesn't change the routed records**, no message: their tag is the name of the route there | FR-010 |
| Exactly one input and one output | **4.2.2 ignores the routes** and sends everything; 5.2.2 routes | FR-009 |
| Unknown operator in a route | Never matches, no message | FR-005 |
| Unknown operator in a processor condition | Doesn't start | FR-005 |
| Field name without `$` in a condition | Never matches, no message | FR-005 |
| Invalid regular expression | Never matches, no message | Not caught, see Edge Cases |
| `in` with a single value instead of a list | Never matches, no message | FR-005 |
| `${VAR}` in the value of a condition | Not replaced, so it never matches | FR-005 |
| Numbers written as text (`"500"`) in a route | Compared as numbers | None needed |
| `gt`, `gte`, `lt` or `lte` in a processor condition | **Compares with 0**, unless the number has a decimal point and no quotes (`500.0`) | FR-011 |
| The name of a processor is empty | Doesn't start | FR-002 |
| A condition on a filter that is used as a processor | **4.2.2 ignores the condition** and changes every record; 5.2.2 applies it | FR-004 |
| `match: "*"` on outputs that routes use | Doesn't affect the routes, but an input without routes still sends to them | FR-010 |
| Repeated key in a processor, as a list | Works | FR-002 |

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Process Records Inside One Input or Output (Priority: P1)

As a platform engineer, I want to attach processors to one input or
output, so that I can change its records without tag patterns that
might also hit other sources.

**Why this priority**: Useful on its own, and routing needs it. Routes
only see parsed fields when a processor does the parsing.

**Independent Test**: Give one of two outputs a processor that adds a
field, and check in Fluent Bit that only that output shows the field.

**Acceptance Scenarios**:

1. **Given** an input with a `parser` processor and a `modify`
   processor, **When** a JSON line comes in, **Then** the record is
   parsed first and modified second, in the order they were defined.
2. **Given** two outputs, one with a `modify` processor that adds a
   field, **When** a record goes to both, **Then** only that output has
   the added field.
3. **Given** a processor with the key `add` twice, **When** a record
   comes in, **Then** both fields are added.
4. **Given** a configuration without processors or routes, **When** the
   module is applied, **Then** all outputs are identical to those of
   spec 001.

---

### User Story 2 - Route Records by Content (Priority: P2)

As a platform engineer, I want to send records to different outputs
based on their content, so that errors can go to an alerting
destination while the rest goes to cheaper storage.

**Why this priority**: The main reason to choose YAML, but it depends
on User Story 1 for parsed fields.

**Independent Test**: Send records with the levels `error`, `info` and
`debug` through two routes, and check which output received each one.

**Acceptance Scenarios**:

1. **Given** a route for `$level` equal to `error` and a default route,
   **When** an error, info and debug record come in, **Then** the first
   output gets only the error and the default output gets the others.
2. **Given** a route with `$ms` greater than `500`, **When** records
   with 10, 700 and 9000 come in, **Then** the route gets 700 and 9000.
3. **Given** a route with the values `error` and `fatal` and the
   operator `in`, **When** an error record comes in, **Then** it takes
   that route.
4. **Given** a record that matches two routes, **When** it comes in,
   **Then** both outputs receive it.
5. **Given** a route to an alias that no output has, **When** I run
   `terraform plan`, **Then** it fails and names the unknown alias.
6. **Given** routes without a default route, **When** I run
   `terraform plan`, **Then** it fails and explains that unmatched
   records would be lost.

---

### User Story 3 - Process Only Some Records (Priority: P3)

As a platform engineer, I want to put a condition on a processor, so
that I can, for example, mark only the error records.

**Why this priority**: Convenient, but rarely the only way to reach
the result.

**Independent Test**: Add a field on the condition that `$level` is
`error`, and check that other records don't have the field.

**Acceptance Scenarios**:

1. **Given** a `content_modifier` processor with the condition `$level`
   equal to `error`, **When** an error and an info record come in,
   **Then** only the error record has the added field.
2. **Given** a condition on a `modify` processor, **When** I run
   `terraform plan`, **Then** it fails, because Fluent Bit 4.2.2 would
   ignore the condition.

---

### Edge Cases

- **Invalid regular expression in a condition**: Fluent Bit uses
  another regex engine than Terraform, so the module can't check this
  reliably. The variable description MUST warn that such a route never
  matches.
- **Line breaks**: spec 001 rejects them because of classic format.
  Processors have no classic form, so there they are allowed, for
  example for Lua code.
- **Some inputs have routes and others don't**: inputs without routes
  keep using tags and `match`.
- **Only processors, no routes**: the classic outputs are `null` as
  well, because classic format has no processors either.

## Requirements *(mandatory)*

### Functional Requirements

**Processors**

- **FR-001**: Module MUST accept an ordered list of log processors on
  each input and each output, and render them in that order.
- **FR-002**: A processor MUST have a non-empty name and MUST support
  plugin-specific settings in the same way as `extra_properties` in
  spec 001: ordered, and a key may repeat.
- **FR-003**: A processor MAY have a condition.
- **FR-004**: Module MUST reject a condition on a processor unless the
  runtime tests prove that it works on every supported Fluent Bit
  version. To start with, that is only `content_modifier`.

**Conditions** (used by processors and routes)

- **FR-005**: A condition MUST combine one or more rules with `and` or
  `or`. Module MUST reject:
  - an operator other than `eq`, `neq`, `gt`, `gte`, `lt`, `lte`,
    `regex`, `not_regex`, `in` and `not_in`
  - a field that doesn't start with `$`
  - null in a list of values
  - `in` and `not_in` without a list of values, and other operators
    without exactly one value
  - a value for `gt`, `gte`, `lt` or `lte` that isn't a number
  - `${VAR}` in a value, except for `regex` and `not_regex`, where
    these characters can be part of the pattern

**Routes**

- **FR-006**: Module MUST accept an ordered list of log routes on each
  input. A route has a name that isn't empty and is unique within the
  input, a condition, and one or more outputs. Module MUST reject a route to an
  output unless exactly one output has that `alias` and no other output
  has it as its plugin name or as the name that Fluent Bit generates for
  it. Module MUST reject an output that two routes of the same input
  name. Module MUST reject an input with routes unless no other input
  has its alias or, when it has none, no other input has its plugin and
  the plugin name is in lower case. Module MUST reject an alias of an
  input or output that is empty or has spaces around it, and, when an
  input has routes, one with a `${VAR}` in it.
- **FR-007**: An input with routes MUST have exactly one default route,
  which receives the records that no other route matches.
- **FR-008**: When every input has routes, module MUST reject an output
  that no route names, because it would never receive anything. An
  output with its own `match` or `match_regex` MUST be accepted: it can
  get the records that a filter sends out again.
- **FR-009**: Module MUST reject routes when there is exactly one input
  and one output. The error message MUST suggest adding a `null`
  output, which was tested to work.
- **FR-010**: The description of the routes MUST say that filters run
  after routing, that parsing for a route belongs in a processor, and
  that inputs without routes still send to every output whose `match`
  fits. It MUST also say that filters see the name of the route as the
  tag.

**Rendering and testing**

- **FR-011**: `yaml_config` MUST contain the processors and routes. As
  soon as either is used, `classic_config` and
  `classic_parsers_config` MUST be `null`, and their descriptions MUST
  say so. In a processor condition, the number for `gt`, `gte`, `lt` and
  `lte` MUST have a decimal point and no quotes.
- **FR-012**: Without processors and routes, all outputs MUST stay
  identical to those of spec 001.
- **FR-013**: The runtime tests MUST cover every acceptance scenario
  that sends records, on every supported Fluent Bit version. They MUST
  show which output received which record.

### Key Entities

- **Processor**: A named step inside one input or output, with ordered
  settings and an optional condition.
- **Condition**: `and` or `or` over one or more rules.
- **Rule**: A field, an operator, and one value or a list of values.
- **Route**: A named connection from one input to one or more outputs,
  with a condition or marked as the default.

### Interface Sketch

This only illustrates the requirements. The planning phase decides the
exact names.

```hcl
inputs = [
  {
    name = "tail"
    tag  = "app"
    extra_properties = [
      { key = "Path", value = "/var/log/app.log" },
    ]

    processors = [
      {
        name = "parser"
        extra_properties = [
          { key = "key_name", value = "log" },
          { key = "parser", value = "app_json" },
        ]
      }
    ]

    routes = [
      {
        name = "errors"
        condition = {
          op    = "or"
          rules = [
            { field = "$level", op = "in", values = ["error", "fatal"] },
            { field = "$ms", op = "gt", value = "5000" },
          ]
        }
        outputs = ["alerts"]
      },
      {
        name    = "other"
        default = true
        outputs = ["archive"]
      }
    ]
  }
]

outputs_ = [
  { name = "http", alias = "alerts" },
  { name = "s3", alias = "archive" },
]
```

## Out of Scope

- Processors and routes for metrics and traces. Fluent Bit accepts such
  routes, but its documentation says they never match.
- The `context` of a rule, such as OpenTelemetry attributes. Conditions
  only look at the record itself.
- Other YAML-only or nested settings: `telemetry`, `upstream_servers`,
  `plugins`, `env`, `includes` and stream processing.
- Translating routes to classic format, for example with `rewrite_tag`.
- Checking the names and settings of processors. As in spec 001, Fluent
  Bit does that; it refuses to start on an unknown one.

## Assumptions

- The oldest supported version is Fluent Bit 4.2, the first one with
  conditional routing.
- Consumers load the YAML file themselves, without FireLens.
- The additions are optional attributes, so existing configurations
  keep working and this is a minor release.
- Principle VI requires validating both formats. A configuration that
  uses these features has no classic format, so only its YAML is
  tested.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: An engineer can split logs by content over two
  destinations using only Terraform variables.
- **SC-002**: In the runtime tests, every record arrives at exactly the
  expected outputs, on every supported Fluent Bit version.
- **SC-003**: Every mistake in "Verified Behavior" that is linked to
  FR-004 through FR-009 makes `terraform plan` fail with a message that
  says how to fix it.
- **SC-004**: All tests of spec 001 pass without changes.
