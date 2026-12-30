# Processors on inputs and outputs (spec 002). They exist in YAML only.

run "processors_yaml" {
  command = plan

  variables {
    inputs = [
      {
        name = "tail"
        tag  = "app"
        processors = [
          {
            name = "parser"
            extra_properties = [
              { key = "key_name", value = "log" },
              { key = "parser", value = "json" },
            ]
          },
          {
            name = "modify"
            extra_properties = [
              { key = "Rename", value = "msg message" },
              { key = "Add", value = "team platform" },
              { key = "Add", value = "stage prd" },
            ]
          },
        ]
      }
    ]
    outputs_ = [
      {
        name = "stdout"
        processors = [
          { name = "modify", extra_properties = [{ key = "Add", value = "output stdout" }] },
        ]
      }
    ]
  }

  assert {
    condition     = output.yaml_config == <<-EOT
      pipeline:
        inputs:
          - Name: "tail"
            Tag: "app"
            processors:
              logs:
                - name: "parser"
                  key_name: "log"
                  parser: "json"
                - name: "modify"
                  Rename: "msg message"
                  Add: ["team platform", "stage prd"]
        outputs:
          - Name: "stdout"
            Match: "*"
            processors:
              logs:
                - name: "modify"
                  Add: "output stdout"
    EOT
    error_message = "Processors must keep their order and that of their settings. Got:\n${output.yaml_config}"
  }

  assert {
    condition     = output.classic_config == null && output.classic_parsers_config == null
    error_message = "Classic format has no processors, so its outputs must be null."
  }
}

run "processors_on_an_output_only" {
  command = plan

  variables {
    inputs   = [{ name = "dummy" }]
    outputs_ = [{ name = "stdout", processors = [{ name = "modify" }] }]
  }

  assert {
    condition     = output.classic_config == null && output.classic_parsers_config == null
    error_message = "A processor on an output must also make the classic outputs null."
  }
}

run "without_processors_and_routes_classic_stays" {
  command = plan

  variables {
    inputs   = [{ name = "dummy", processors = [], routes = [] }]
    outputs_ = [{ name = "stdout", processors = [] }]
  }

  assert {
    condition     = output.classic_config != null && output.classic_parsers_config != null
    error_message = "Empty lists must not count as using the features."
  }

  assert {
    condition     = !strcontains(output.yaml_config, "processors") && !strcontains(output.yaml_config, "routes")
    error_message = "Empty lists must not be rendered."
  }
}

run "processor_condition" {
  command = plan

  variables {
    inputs = [
      {
        name = "dummy"
        processors = [
          {
            name = "content_modifier"
            extra_properties = [
              { key = "action", value = "upsert" },
              { key = "key", value = "urgent" },
              { key = "value", value = "yes" },
            ]
            condition = {
              rules = [{ field = "$level", op = "eq", value = "error" }]
            }
          }
        ]
      }
    ]
  }

  assert {
    condition     = output.yaml_config == <<-EOT
      pipeline:
        inputs:
          - Name: "dummy"
            processors:
              logs:
                - name: "content_modifier"
                  action: "upsert"
                  key: "urgent"
                  value: "yes"
                  condition: {"op":"and","rules":[{"field":"$level","op":"eq","value":"error"}]}
    EOT
    error_message = "Got:\n${output.yaml_config}"
  }
}

run "processor_condition_compares_numbers" {
  command = plan

  variables {
    inputs = [{ name = "dummy" }]
    outputs_ = [
      {
        name = "stdout"
        processors = [
          {
            name = "content_modifier"
            condition = {
              rules = [
                { field = "$a", op = "gt", value = "500" },
                { field = "$a", op = "gte", value = "-1" },
                { field = "$a", op = "lt", value = "0.5" },
                { field = "$a", op = "lte", value = "500.0" },
                { field = "$a", op = "eq", value = "500" },
                { field = "$a", op = "in", values = ["500", "501"] },
              ]
            }
          }
        ]
      }
    ]
  }

  assert {
    condition = strcontains(output.yaml_config, join(",", [
      "[{\"field\":\"$a\",\"op\":\"gt\",\"value\":500.0}",
      "{\"field\":\"$a\",\"op\":\"gte\",\"value\":-1.0}",
      "{\"field\":\"$a\",\"op\":\"lt\",\"value\":0.5}",
      "{\"field\":\"$a\",\"op\":\"lte\",\"value\":500.0}",
      "{\"field\":\"$a\",\"op\":\"eq\",\"value\":\"500\"}",
      "{\"field\":\"$a\",\"op\":\"in\",\"value\":[\"500\",\"501\"]}]",
    ]))
    error_message = "gt, gte, lt and lte need a number with a decimal point, the other operators need text. Got:\n${output.yaml_config}"
  }
}

run "processor_value_with_line_breaks" {
  command = plan

  variables {
    inputs = [
      {
        name = "dummy"
        processors = [
          { name = "lua", extra_properties = [{ key = "code", value = "if a < 1 then\n  b = \"x\"\nend\n" }] },
        ]
      }
    ]
  }

  assert {
    condition     = strcontains(output.yaml_config, "\n            code: \"if a \\u003c 1 then\\n  b = \\\"x\\\"\\nend\\n\"\n")
    error_message = "Line breaks must be escaped, so the value stays on one line. Got:\n${output.yaml_config}"
  }
}

# ── Rejected in inputs and in outputs_ ──
# Every run differs in one way from a valid processor.

run "input_processor_empty_name" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "" }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_reserved_key_name" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "modify", extra_properties = [{ key = "Name", value = "x" }] }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_reserved_key_condition" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "modify", extra_properties = [{ key = "condition", value = "x" }] }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_invalid_key" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "modify", extra_properties = [{ key = "bad key", value = "x" }] }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_empty_value" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "modify", extra_properties = [{ key = "action", value = " " }] }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_repeats_not_adjacent" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "modify", extra_properties = [{ key = "Add", value = "a 1" }, { key = "Set", value = "b 2" }, { key = "add", value = "c 3" }] }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_condition_on_a_filter" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "modify", extra_properties = [{ key = "Add", value = "a 1" }], condition = { rules = [{ field = "$level", op = "eq", value = "error" }] } }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_condition_unknown_operator" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "equals", value = "error" }] } }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_condition_field_without_dollar" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "content_modifier", condition = { rules = [{ field = "level", op = "eq", value = "error" }] } }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_condition_in_with_one_value" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "in", value = "error" }] } }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_condition_in_with_empty_values" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "in", values = [] }] } }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_condition_in_with_null" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "in", values = ["error", null] }] } }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_condition_eq_with_values" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "eq", values = ["error"] }] } }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_condition_eq_with_value_and_values" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "eq", value = "error", values = ["error"] }] } }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_condition_eq_without_value" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "eq" }] } }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_condition_gt_with_text" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$ms", op = "gt", value = "slow" }] } }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_condition_variable_in_value" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "eq", value = "$${LEVEL}" }] } }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_condition_variable_in_values" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "in", values = ["error", "$${LEVEL}"] }] } }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_condition_without_rules" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "content_modifier", condition = { rules = [] } }] }]
  }
  expect_failures = [var.inputs]
}

run "input_processor_condition_unknown_combination" {
  command = plan
  variables {
    inputs = [{ name = "dummy", processors = [{ name = "content_modifier", condition = { op = "xor", rules = [{ field = "$level", op = "eq", value = "error" }] } }] }]
  }
  expect_failures = [var.inputs]
}

run "output_processor_empty_name" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = " " }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_reserved_key_name" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "modify", extra_properties = [{ key = "Name", value = "x" }] }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_reserved_key_condition" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "modify", extra_properties = [{ key = "condition", value = "x" }] }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_invalid_key" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "modify", extra_properties = [{ key = "bad key", value = "x" }] }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_empty_value" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "modify", extra_properties = [{ key = "action", value = " " }] }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_repeats_not_adjacent" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "modify", extra_properties = [{ key = "Add", value = "a 1" }, { key = "Set", value = "b 2" }, { key = "add", value = "c 3" }] }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_condition_on_a_filter" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "modify", extra_properties = [{ key = "Add", value = "a 1" }], condition = { rules = [{ field = "$level", op = "eq", value = "error" }] } }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_condition_unknown_operator" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "equals", value = "error" }] } }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_condition_field_without_dollar" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "content_modifier", condition = { rules = [{ field = "level", op = "eq", value = "error" }] } }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_condition_in_with_one_value" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "in", value = "error" }] } }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_condition_in_with_empty_values" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "in", values = [] }] } }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_condition_in_with_null" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "in", values = ["error", null] }] } }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_condition_eq_with_values" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "eq", values = ["error"] }] } }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_condition_eq_with_value_and_values" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "eq", value = "error", values = ["error"] }] } }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_condition_eq_without_value" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "eq" }] } }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_condition_gt_with_text" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$ms", op = "gt", value = "slow" }] } }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_condition_variable_in_value" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "eq", value = "$${LEVEL}" }] } }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_condition_variable_in_values" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "content_modifier", condition = { rules = [{ field = "$level", op = "in", values = ["error", "$${LEVEL}"] }] } }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_condition_without_rules" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "content_modifier", condition = { rules = [] } }] }]
  }
  expect_failures = [var.outputs_]
}

run "output_processor_condition_unknown_combination" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", processors = [{ name = "content_modifier", condition = { op = "xor", rules = [{ field = "$level", op = "eq", value = "error" }] } }] }]
  }
  expect_failures = [var.outputs_]
}

run "input_extra_property_processors" {
  command = plan
  variables {
    inputs = [{ name = "dummy", extra_properties = [{ key = "processors", value = "x" }] }]
  }
  expect_failures = [var.inputs]
}

run "input_extra_property_routes" {
  command = plan
  variables {
    inputs = [{ name = "dummy", extra_properties = [{ key = "Routes", value = "x" }] }]
  }
  expect_failures = [var.inputs]
}

run "output_extra_property_processors" {
  command = plan
  variables {
    outputs_ = [{ name = "stdout", extra_properties = [{ key = "processors", value = "x" }] }]
  }
  expect_failures = [var.outputs_]
}
