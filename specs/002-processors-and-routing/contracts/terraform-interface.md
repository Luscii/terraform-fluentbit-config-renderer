# Terraform Interface Contract: Additions to Spec 001

## Processors, on `inputs` and `outputs_`

```hcl
processors = optional(list(object({
  name = string
  extra_properties = optional(list(object({
    key   = string
    value = string
  })), [])
  condition = optional(object({
    op = optional(string, "and")
    rules = list(object({
      field  = string
      op     = string
      value  = optional(string)
      values = optional(list(string))
    }))
  }))
})), [])
```

## Routes, on `inputs`

```hcl
routes = optional(list(object({
  name      = string
  condition = optional(object({ ... })) # the same type as above
  default   = optional(bool, false)
  outputs   = list(string) # aliases of outputs_
})), [])
```

## What Is Rejected

| Check | Requirement | Where |
|---|---|---|
| Processor key: invalid name, empty value, `name` or `condition`, or a repeated key that isn't adjacent | FR-002 | both variables |
| Condition on a processor other than `content_modifier` | FR-004 | both variables |
| No rules, or `op` other than `and` and `or` | FR-005 | both variables |
| Unknown operator | FR-005 | both variables |
| Field without `$` | FR-005 | both variables |
| `value` and `values` don't fit the operator | FR-005 | both variables |
| Value that isn't a number for `gt`, `gte`, `lt`, `lte` | FR-005 | both variables |
| `${VAR}` in a value, except in a regular expression | FR-005 | both variables |
| Two routes with the same name in one input | FR-006 | `inputs` |
| A route without outputs | FR-006 | `inputs` |
| Two routes of one input with the same output | FR-006 | `inputs` |
| A route with both or neither of `condition` and `default` | FR-007 | `inputs` |
| Not exactly one default route | FR-007 | `inputs` |
| Alias that no output, or more than one output, has | FR-006 | `yaml_config` |
| Alias that is the plugin name of another output, or the name Fluent Bit generates for it (`stdout.0`) | FR-006 | `yaml_config` |
| Output that no route names, when every input has routes | FR-008 | `yaml_config` |
| Routes with exactly one input and one output | FR-009 | `yaml_config` |

## Outputs

| Output | Without processors and routes | With |
|---|---|---|
| `classic_config` | unchanged | `null` |
| `classic_parsers_config` | unchanged | `null` |
| `yaml_config` | unchanged | contains them |

## Rendered YAML

```yaml
pipeline:
  inputs:
    - Name: "tail"
      Tag: "app"
      processors:
        logs:
          - name: "content_modifier"
            action: "upsert"
            key: "urgent"
            value: "yes"
            condition: {"op":"and","rules":[{"field":"$level","op":"eq","value":"error"}]}
      routes:
        logs:
          - name: "errors"
            condition: {"op":"or","rules":[{"field":"$level","op":"in","value":["error","fatal"]}]}
            to: {"outputs":["alerts"]}
          - name: "other"
            condition: {"default":true}
            to: {"outputs":["archive"]}
```
