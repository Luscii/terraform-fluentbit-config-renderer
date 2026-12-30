# Implementation Plan: Processors and Conditional Routing

**Branch**: `002-processors-and-routing` | **Date**: 2026-12-30 | **Spec**: [spec.md](./spec.md)

## Summary

`inputs` and `outputs_` get an optional `processors` list, and `inputs`
also gets an optional `routes` list. Both are rendered in `yaml_config`
only. As soon as one of them is used, the two classic outputs are
`null`. Most of the work is validation, because Fluent Bit accepts most
mistakes without a message.

## Technical Context

**Language/Version**: HCL (Terraform >= 1.3.2, unchanged)
**Dependencies**: None
**Testing**: `terraform test` for the rendered text and the
validations; `scripts/test-runtime.sh` for the behavior in Fluent Bit
4.2.2 and 5.2.2
**Compatibility**: Only new optional attributes, so a minor release

## Design Decisions

The interface is in
[contracts/terraform-interface.md](./contracts/terraform-interface.md).

1. **Conditions and route targets are rendered as one-line JSON.** YAML
   accepts JSON, the order of these keys doesn't matter, and it saves a
   level of template code. The settings of a processor are rendered
   line by line, because their order does matter.
2. **Values in processors are encoded with `jsonencode()`.** For a value
   with line breaks, `yamlencode()` writes a multi-line block, which
   breaks the indentation. `jsonencode()` keeps it on one line and
   writes `<` as `\u003c`, which Fluent Bit reads correctly (tested with
   Lua code).
3. **Checks across variables are preconditions on `yaml_config`.** A
   validation block can only look at another variable from Terraform
   1.9 on. This covers the existence of an alias (FR-006), outputs that
   no route uses (FR-008), and one input with one output (FR-009).
4. **A list of values has its own attribute.** `value` is for one value
   and `values` for `in` and `not_in`. Terraform has no type for "text
   or list".
5. **`per_record_routing` is left out.** Records from one chunk were
   split correctly with and without it, on both versions.
6. **The condition type is written out three times**, for processors on
   inputs, processors on outputs, and routes. Terraform can't name a
   type for reuse.

## Constitution Check

| Principle | Result |
|---|---|
| I. Test first | Tests are written and fail; implementation waits for approval |
| II. Simplicity | One module, no new files except tests |
| III. Validate and format | `pre-commit run --all-files` at the end of every phase |
| IV. Examples | New `examples/routing`; `complete` stays as it is, because it shows both formats |
| V. Self-documenting variables | Typed attributes, with validation for operators |
| VI. Runtime validation | Real records through both Fluent Bit versions, YAML only (see the spec's assumptions) |

Principle IV asks for a complete example with all supported features.
Adding processors to it would set its classic outputs to `null`, so it
could no longer show the classic format. That is why routing gets its
own example.

## Files

```text
variables.tf                    processors, routes and their validations
locals.tf                       rendering
outputs.tf                      null for classic, preconditions for yaml
scripts/test-runtime.sh         YAML-only cases, several outputs
tests/processors.tftest.hcl     new
tests/routes.tftest.hcl         new
tests/runtime/<6 cases>/        new
examples/routing/               new
README.md                       usage, limits and test instructions
```

`templates/yaml.tftpl` doesn't change: the new lines are part of the
lines of an input or output.

## Changes to the Runtime Test

- A case with a file named `yaml-only` runs in YAML only. The marker is
  explicit, so a classic output that is `null` by mistake still fails
  the other cases.
- To show which output received a record, each output in a routing case
  adds a field `output` with a processor. Outputs write independently
  of each other, so the records are sorted by that field before they
  are compared. The order within one output still counts.
