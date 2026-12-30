# Routes on inputs (spec 002): records go to an output based on their content.
# They exist in YAML only.

# Valid for most runs below; a run replaces what it tests.
variables {
  outputs_ = [
    { name = "stdout", alias = "alerts" },
    { name = "stdout", alias = "archive" },
  ]
}

run "routes_yaml" {
  command = plan

  variables {
    inputs = [
      {
        name = "tail"
        tag  = "app"
        routes = [
          {
            name = "errors"
            condition = {
              op = "or"
              rules = [
                { field = "$level", op = "in", values = ["error", "fatal"] },
                { field = "$ms", op = "gt", value = "5000" },
              ]
            }
            outputs = ["alerts", "archive"]
          },
          { name = "other", default = true, outputs = ["rest"] },
        ]
      }
    ]
    outputs_ = [
      { name = "stdout", alias = "alerts" },
      { name = "stdout", alias = "archive" },
      { name = "stdout", alias = "rest" },
    ]
  }

  assert {
    condition     = output.yaml_config == <<-EOT
      pipeline:
        inputs:
          - Name: "tail"
            Tag: "app"
            routes:
              logs:
                - name: "errors"
                  condition: {"op":"or","rules":[{"field":"$level","op":"in","value":["error","fatal"]},{"field":"$ms","op":"gt","value":"5000"}]}
                  to: {"outputs":["alerts","archive"]}
                - name: "other"
                  condition: {"default":true}
                  to: {"outputs":["rest"]}
        outputs:
          - Name: "stdout"
            Match: "*"
            Alias: "alerts"
          - Name: "stdout"
            Match: "*"
            Alias: "archive"
          - Name: "stdout"
            Match: "*"
            Alias: "rest"
    EOT
    error_message = "Got:\n${output.yaml_config}"
  }

  assert {
    condition     = output.classic_config == null && output.classic_parsers_config == null
    error_message = "Classic format has no routes, so its outputs must be null."
  }
}

run "routes_accept_every_operator" {
  command = plan

  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          {
            name = "all"
            condition = {
              rules = [
                { field = "$a", op = "eq", value = "" },
                { field = "$a", op = "neq", value = "x" },
                { field = "$a", op = "gt", value = "-1" },
                { field = "$a", op = "gte", value = "0" },
                { field = "$a", op = "lt", value = "10.5" },
                { field = "$a", op = "lte", value = "10" },
                { field = "$a['b']", op = "regex", value = "^$${a}" },
                { field = "$a", op = "not_regex", value = "b" },
                { field = "$a", op = "in", values = ["1"] },
                { field = "$a", op = "not_in", values = ["1", "2"] },
              ]
            }
            outputs = ["alerts"]
          },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }

  assert {
    condition     = length(regexall("\"field\":", output.yaml_config)) == 10
    error_message = "All ten operators must be rendered. Got:\n${output.yaml_config}"
  }
}

# Two inputs may use the same route names and outputs. An output that no route names is
# fine as long as one input has no routes.
run "routes_next_to_an_input_without_routes" {
  command = plan

  variables {
    inputs = [
      { name = "dummy", tag = "unrouted" },
      { name = "dummy", alias = "app", routes = [{ name = "other", default = true, outputs = ["alerts"] }] },
      { name = "dummy", alias = "web", routes = [{ name = "other", default = true, outputs = ["alerts"] }] },
      { name = "tail", routes = [{ name = "other", default = true, outputs = ["alerts"] }] },
    ]
  }

  assert {
    condition     = length(regexall("routes:", output.yaml_config)) == 3
    error_message = "Got:\n${output.yaml_config}"
  }
}

# ── Rejected by the inputs variable ──
# Every run differs in one way from a valid set of routes.

run "route_names_not_unique" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }, outputs = ["alerts"] },
          { name = "errors", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "routes_without_default" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }, outputs = ["alerts"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "routes_with_two_defaults" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "other", default = true, outputs = ["archive"] },
          { name = "another", default = true, outputs = ["alerts"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "route_with_condition_and_default" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }, default = true, outputs = ["alerts"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "route_without_condition_and_default" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "route_without_outputs" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }, outputs = [] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

# Fluent Bit would send this output the records of only one of the two routes.
run "output_in_two_routes" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }, outputs = ["alerts", "archive"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

# Fluent Bit 4.2 would give the routes to the first input with this plugin.
run "input_with_routes_is_not_the_only_one_with_its_plugin" {
  command = plan
  variables {
    inputs = [
      { name = "dummy", tag = "unrouted" },
      { name = "dummy", routes = [{ name = "other", default = true, outputs = ["alerts"] }] },
    ]
  }
  expect_failures = [var.inputs]
}

# ... or to the first input with this alias.
run "input_with_routes_shares_its_alias" {
  command = plan
  variables {
    inputs = [
      { name = "tail", alias = "app" },
      { name = "dummy", alias = "app", routes = [{ name = "other", default = true, outputs = ["alerts"] }] },
    ]
  }
  expect_failures = [var.inputs]
}

# ... or to none, and then the records are lost.
run "input_with_routes_has_capitals_in_its_plugin_name" {
  command = plan
  variables {
    inputs = [
      { name = "Dummy", routes = [{ name = "other", default = true, outputs = ["alerts"] }] },
      { name = "tail" },
    ]
  }
  expect_failures = [var.inputs]
}

# Fluent Bit doesn't start with an empty alias.
run "input_with_an_empty_alias" {
  command = plan
  variables {
    inputs = [
      { name = "tail" },
      { name = "tail", alias = "", routes = [{ name = "other", default = true, outputs = ["alerts"] }] },
    ]
  }
  expect_failures = [var.inputs]
}

# Fluent Bit 4.2 takes " app " for "app", so the routes would go to the first input.
run "input_alias_with_spaces_around_it" {
  command = plan
  variables {
    inputs = [
      { name = "tail", alias = " app " },
      { name = "tail", alias = "app", routes = [{ name = "other", default = true, outputs = ["alerts"] }] },
    ]
  }
  expect_failures = [var.inputs]
}

run "output_with_an_empty_alias" {
  command = plan
  variables {
    inputs   = [{ name = "dummy" }]
    outputs_ = [{ name = "stdout", alias = "" }]
  }
  expect_failures = [var.outputs_]
}

# A route can't find this output, and its records are lost.
run "output_alias_with_a_space_after_it" {
  command = plan
  variables {
    inputs = [{ name = "dummy", routes = [{ name = "other", default = true, outputs = ["alerts "] }] }]
    outputs_ = [
      { name = "stdout", alias = "alerts " },
      { name = "null" },
    ]
  }
  expect_failures = [var.outputs_]
}

# A space inside an alias is fine.
run "alias_with_a_space_inside" {
  command = plan
  variables {
    inputs = [
      { name = "tail" },
      { name = "tail", alias = "my app", routes = [{ name = "other", default = true, outputs = ["all alerts"] }] },
    ]
    outputs_ = [{ name = "stdout", alias = "all alerts" }]
  }
  assert {
    condition     = strcontains(output.yaml_config, "my app")
    error_message = "An alias can contain a space."
  }
}

# Fluent Bit replaces a variable in an alias, but not where routes look for it.
run "routes_and_an_input_alias_with_a_variable" {
  command = plan
  variables {
    inputs = [
      { name = "tail" },
      { name = "tail", alias = "$${APP}", routes = [{ name = "other", default = true, outputs = ["alerts"] }] },
    ]
    outputs_ = [{ name = "stdout", alias = "alerts" }]
  }
  expect_failures = [output.yaml_config]
}

run "routes_and_an_output_alias_with_a_variable" {
  command = plan
  variables {
    inputs = [{ name = "dummy", routes = [{ name = "other", default = true, outputs = ["$${DEST}", "alerts"] }] }]
    outputs_ = [
      { name = "stdout", alias = "$${DEST}" },
      { name = "null", alias = "alerts" },
    ]
  }
  expect_failures = [output.yaml_config]
}

run "alias_with_a_variable_without_routes" {
  command = plan
  variables {
    inputs   = [{ name = "tail", alias = "$${APP}" }]
    outputs_ = [{ name = "stdout", alias = "$${DEST}" }]
  }
  assert {
    condition     = strcontains(output.classic_config, "$${APP}") && strcontains(output.classic_config, "$${DEST}")
    error_message = "Without routes, an alias can contain a variable."
  }
}

# Fluent Bit then loses the records, without an error.
run "route_empty_name" {
  command = plan
  variables {
    inputs = [{ name = "dummy", routes = [{ name = "", default = true, outputs = ["alerts"] }] }]
  }
  expect_failures = [var.inputs]
}

run "route_condition_unknown_operator" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "equals", value = "error" }] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "route_condition_field_without_dollar" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "level", op = "eq", value = "error" }] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "route_condition_in_with_one_value" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "in", value = "error" }] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "route_condition_in_with_empty_values" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "in", values = [] }] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "route_condition_in_with_null" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "in", values = ["error", null] }] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

# null equals the alias of an output without one.
run "route_to_output_null" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "in", values = ["error"] }] }, outputs = [null] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
    outputs_ = [{ name = "stdout" }, { name = "stdout", alias = "archive" }]
  }
  expect_failures = [var.inputs]
}

run "route_condition_eq_with_values" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", values = ["error"] }] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "route_condition_eq_with_value_and_values" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "error", values = ["error"] }] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "route_condition_eq_without_value" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq" }] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "route_condition_gt_with_text" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$ms", op = "gt", value = "slow" }] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "route_condition_variable_in_value" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "$${LEVEL}" }] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "route_condition_variable_in_values" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "in", values = ["error", "$${LEVEL}"] }] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "route_condition_without_rules" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

run "route_condition_unknown_combination" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { op = "xor", rules = [{ field = "$level", op = "eq", value = "error" }] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
  }
  expect_failures = [var.inputs]
}

# ── Rejected by the yaml_config output ──
# These look at inputs and outputs_ together.

run "route_to_unknown_alias" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }, outputs = ["typo"] },
          { name = "other", default = true, outputs = ["archive", "alerts"] },
        ]
      }
    ]
  }
  expect_failures = [output.yaml_config]
}

run "route_to_alias_of_two_outputs" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
    outputs_ = [
      { name = "stdout", alias = "alerts" },
      { name = "stdout", alias = "alerts" },
      { name = "stdout", alias = "archive" },
    ]
  }
  expect_failures = [output.yaml_config]
}

run "route_to_alias_that_is_another_plugin" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }, outputs = ["stdout"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
    outputs_ = [
      { name = "http", alias = "stdout" },
      { name = "stdout", alias = "archive" },
    ]
  }
  expect_failures = [output.yaml_config]
}

run "route_to_alias_that_is_its_own_plugin" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }, outputs = ["http"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
    outputs_ = [
      { name = "http", alias = "http" },
      { name = "stdout", alias = "archive" },
    ]
  }
  assert {
    condition     = strcontains(output.yaml_config, "to: {\"outputs\":[\"http\"]}")
    error_message = "An alias that equals only its own plugin name is unambiguous."
  }
}

# Fluent Bit names every output <plugin>.<index>, counted over all outputs.
run "route_to_alias_that_is_a_generated_name" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }, outputs = ["stdout.0"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
    outputs_ = [
      { name = "stdout", alias = "archive" },
      { name = "stdout", alias = "stdout.0" },
    ]
  }
  expect_failures = [output.yaml_config]
}

# Here Fluent Bit sends the records to both outputs.
run "route_to_alias_that_is_a_later_generated_name" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }, outputs = ["stdout.1"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
    outputs_ = [
      { name = "http", alias = "stdout.1" },
      { name = "stdout", alias = "archive" },
    ]
  }
  expect_failures = [output.yaml_config]
}

run "route_to_alias_that_is_its_own_generated_name" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }, outputs = ["stdout.0"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
    outputs_ = [
      { name = "stdout", alias = "stdout.0" },
      { name = "http", alias = "archive" },
    ]
  }
  assert {
    condition     = strcontains(output.yaml_config, "to: {\"outputs\":[\"stdout.0\"]}")
    error_message = "An alias that equals only its own generated name is unambiguous."
  }
}

# A filter such as rewrite_tag sends records out again, and those follow their tag.
run "output_that_no_route_names_with_a_match" {
  command = plan
  variables {
    inputs = [{ name = "dummy", tag = "app", routes = [{ name = "all", default = true, outputs = ["archive"] }] }]
    outputs_ = [
      { name = "stdout", alias = "archive" },
      { name = "stdout", match = "alerts" },
    ]
  }
  assert {
    condition     = strcontains(output.yaml_config, "alerts")
    error_message = "An output with its own match must be accepted"
  }
}

run "output_that_no_route_names_with_a_match_regex" {
  command = plan
  variables {
    inputs = [{ name = "dummy", tag = "app", routes = [{ name = "all", default = true, outputs = ["archive"] }] }]
    outputs_ = [
      { name = "stdout", alias = "archive" },
      { name = "stdout", match_regex = "^alerts" },
    ]
  }
  assert {
    condition     = strcontains(output.yaml_config, "alerts")
    error_message = "An output with its own match must be accepted"
  }
}

run "output_that_no_route_names" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "errors", condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }, outputs = ["alerts"] },
          { name = "other", default = true, outputs = ["archive"] },
        ]
      }
    ]
    outputs_ = [
      { name = "stdout", alias = "alerts" },
      { name = "stdout", alias = "archive" },
      { name = "stdout", alias = "forgotten" },
    ]
  }
  expect_failures = [output.yaml_config]
}

run "routes_with_one_input_and_one_output" {
  command = plan
  variables {
    inputs = [
      {
        name = "dummy"
        routes = [
          { name = "other", default = true, outputs = ["alerts"] },
        ]
      }
    ]
    outputs_ = [
      { name = "stdout", alias = "alerts" },
    ]
  }
  expect_failures = [output.yaml_config]
}
