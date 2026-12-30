# Tests for input validation (enum constraints, edge cases)

# T048: Service log_level validation
run "service_log_level_valid" {
  command = plan

  variables {
    service = {
      log_level = "debug"
    }
  }

  assert {
    condition     = strcontains(output.classic_config, "Log_Level")
    error_message = "Valid log_level should render"
  }
}

run "service_log_level_invalid" {
  command = plan

  variables {
    service = {
      log_level = "verbose"
    }
  }

  expect_failures = [
    var.service,
  ]
}

# T048: Parser format validation
run "parser_format_valid" {
  command = plan

  variables {
    parsers = [
      {
        name   = "my-parser"
        format = "json"
      }
    ]
  }

  assert {
    condition     = strcontains(output.classic_parsers_config, "json")
    error_message = "Valid parser format should render"
  }
}

run "parser_format_invalid" {
  command = plan

  variables {
    parsers = [
      {
        name   = "my-parser"
        format = "xml"
      }
    ]
  }

  expect_failures = [
    var.parsers,
  ]
}

# T048: Multiline parser type validation
run "multiline_parser_type_valid" {
  command = plan

  variables {
    multiline_parsers = [
      {
        name         = "my-ml-parser"
        type         = "eq"
        match_string = "END"
      }
    ]
  }

  assert {
    condition     = strcontains(output.classic_parsers_config, "match_string END")
    error_message = "Valid multiline parser type should render"
  }
}

run "multiline_parser_type_invalid" {
  command = plan

  variables {
    multiline_parsers = [
      {
        name         = "my-ml-parser"
        type         = "pcre"
        match_string = "END"
      }
    ]
  }

  expect_failures = [
    var.multiline_parsers,
  ]
}

# T048: Empty inputs produce empty config
run "empty_inputs_produce_empty_config" {
  command = plan

  assert {
    condition     = output.classic_config == ""
    error_message = "Empty inputs should produce empty classic config"
  }

  assert {
    condition     = output.yaml_config == ""
    error_message = "Empty inputs should produce empty YAML config"
  }
}

# T048: extra_properties values pass through unescaped
run "extra_properties_passthrough" {
  command = plan

  variables {
    inputs = [
      {
        name = "tail"
        extra_properties = [
          { key = "Path", value = "/var/log/containers/*.log" },
          { key = "Regex", value = "^(?<time>[^ ]+) (?<log>.*)$" },
        ]
      }
    ]
  }

  assert {
    condition     = strcontains(output.classic_config, "/var/log/containers/*.log")
    error_message = "File path with glob should pass through unescaped"
  }

  assert {
    condition     = strcontains(output.classic_config, "^(?<time>[^ ]+) (?<log>.*)$")
    error_message = "Regex pattern should pass through unescaped"
  }
}

# T048: Section with only Name property renders correctly
run "minimal_section_name_only" {
  command = plan

  variables {
    inputs = [
      {
        name = "dummy"
      }
    ]
  }

  assert {
    condition     = strcontains(output.classic_config, "[INPUT]")
    error_message = "Minimal INPUT should have section header"
  }

  assert {
    condition     = strcontains(output.classic_config, "Name dummy")
    error_message = "Minimal INPUT should have Name property"
  }
}

# T048: Service with null (default) produces no SERVICE block
run "null_service_no_section" {
  command = plan

  variables {
    inputs = [
      {
        name = "tail"
        tag  = "app.logs"
      }
    ]
  }

  assert {
    condition     = !strcontains(output.classic_config, "[SERVICE]")
    error_message = "Null service should not produce SERVICE section"
  }
}

# Mistakes that Fluent Bit only reports when the container starts

run "regex_parser_without_regex" {
  command = plan

  variables {
    parsers = [{ name = "p", format = "regex" }]
  }

  expect_failures = [var.parsers]
}

run "input_log_level_invalid" {
  command = plan

  variables {
    inputs = [{ name = "dummy", log_level = "verbose" }]
  }

  expect_failures = [var.inputs]
}

run "filter_log_level_invalid" {
  command = plan

  variables {
    filters = [{ name = "grep", log_level = "verbose" }]
  }

  expect_failures = [var.filters]
}

run "output_log_level_invalid" {
  command = plan

  variables {
    outputs_ = [{ name = "stdout", log_level = "verbose" }]
  }

  expect_failures = [var.outputs_]
}

run "multiline_regex_without_rules" {
  command = plan

  variables {
    multiline_parsers = [{ name = "m", type = "regex" }]
  }

  expect_failures = [var.multiline_parsers]
}

run "multiline_endswith_without_match_string" {
  command = plan

  variables {
    multiline_parsers = [{ name = "m", type = "endswith" }]
  }

  expect_failures = [var.multiline_parsers]
}

run "multiline_parsers_with_the_same_name" {
  command = plan

  variables {
    multiline_parsers = [
      { name = "stack", type = "endswith", match_string = "\\" },
      { name = "stack", type = "endswith", match_string = "-" },
    ]
  }

  expect_failures = [var.multiline_parsers]
}

# Fluent Bit ignores capitals here, unlike in the names of normal parsers.
run "multiline_parsers_that_differ_in_capitals" {
  command = plan

  variables {
    multiline_parsers = [
      { name = "stack", type = "endswith", match_string = "\\" },
      { name = "STACK", type = "endswith", match_string = "-" },
    ]
  }

  expect_failures = [var.multiline_parsers]
}

run "multiline_parser_with_the_name_of_a_built_in_one" {
  command = plan

  variables {
    multiline_parsers = [
      { name = "Java", type = "endswith", match_string = "\\" },
    ]
  }

  expect_failures = [var.multiline_parsers]
}

run "multiline_parser_with_a_name_that_is_built_in_from_version_5" {
  command = plan

  variables {
    multiline_parsers = [
      { name = "json", type = "endswith", match_string = "\\" },
    ]
  }

  expect_failures = [var.multiline_parsers]
}

run "multiline_first_rule_not_start_state" {
  command = plan

  variables {
    multiline_parsers = [
      {
        name  = "m"
        type  = "regex"
        rules = [{ state = "cont", regex = "/^x/", next_state = "cont" }]
      }
    ]
  }

  expect_failures = [var.multiline_parsers]
}

run "multiline_unknown_next_state" {
  command = plan

  variables {
    multiline_parsers = [
      {
        name  = "m"
        type  = "regex"
        rules = [{ state = "start_state", regex = "/^x/", next_state = "cont" }]
      }
    ]
  }

  expect_failures = [var.multiline_parsers]
}

# Fluent Bit accepts several states in a later rule ...
run "multiline_rule_with_several_states" {
  command = plan

  variables {
    multiline_parsers = [
      {
        name = "m"
        type = "regex"
        rules = [
          { state = "start_state", regex = "/^x/", next_state = "cont1" },
          { state = "cont1, cont2", regex = "/^y/", next_state = "cont2" },
        ]
      }
    ]
  }

  assert {
    condition     = strcontains(output.classic_parsers_config, "rule \"cont1, cont2\" \"/^y/\" \"cont2\"")
    error_message = "A rule can have several states, separated by commas"
  }
}

# ... but with start_state in a list, it never joins lines and logs nothing.
run "multiline_start_state_in_a_list" {
  command = plan

  variables {
    multiline_parsers = [
      {
        name = "m"
        type = "regex"
        rules = [
          { state = "start_state,cont", regex = "/^x/", next_state = "cont" },
          { state = "cont", regex = "/^y/", next_state = "cont" },
        ]
      }
    ]
  }

  expect_failures = [var.multiline_parsers]
}

run "multiline_start_state_in_a_later_list" {
  command = plan
  variables {
    multiline_parsers = [{
      name = "m"
      type = "regex"
      rules = [
        { state = "start_state", regex = "/^[A-Z]/", next_state = "cont" },
        { state = "cont,start_state", regex = "/^ /", next_state = "cont" },
      ]
    }]
  }
  expect_failures = [var.multiline_parsers]
}

run "multiline_empty_state" {
  command = plan
  variables {
    multiline_parsers = [{
      name = "m"
      type = "regex"
      rules = [
        { state = "start_state", regex = "/^[A-Z]/", next_state = "cont" },
        { state = "cont,", regex = "/^ /", next_state = "cont" },
      ]
    }]
  }
  expect_failures = [var.multiline_parsers]
}

# Matches every line, so all records become one.
run "multiline_regex_empty" {
  command = plan
  variables {
    multiline_parsers = [{
      name = "m"
      type = "regex"
      rules = [
        { state = "start_state", regex = "/^[A-Z]/", next_state = "cont" },
        { state = "cont", regex = "//", next_state = "cont" },
      ]
    }]
  }
  expect_failures = [var.multiline_parsers]
}

# The next three never match, so no lines are joined.
run "multiline_regex_without_closing_slash" {
  command = plan
  variables {
    multiline_parsers = [{
      name = "m"
      type = "regex"
      rules = [
        { state = "start_state", regex = "/^[A-Z]/", next_state = "cont" },
        { state = "cont", regex = "/^ ", next_state = "cont" },
      ]
    }]
  }
  expect_failures = [var.multiline_parsers]
}

run "multiline_regex_without_opening_slash" {
  command = plan
  variables {
    multiline_parsers = [{
      name = "m"
      type = "regex"
      rules = [
        { state = "start_state", regex = "/^[A-Z]/", next_state = "cont" },
        { state = "cont", regex = "^ /", next_state = "cont" },
      ]
    }]
  }
  expect_failures = [var.multiline_parsers]
}

run "multiline_regex_with_unknown_option" {
  command = plan
  variables {
    multiline_parsers = [{
      name = "m"
      type = "regex"
      rules = [
        { state = "start_state", regex = "/^[A-Z]/", next_state = "cont" },
        { state = "cont", regex = "/^ /g", next_state = "cont" },
      ]
    }]
  }
  expect_failures = [var.multiline_parsers]
}

# Never matches in classic format.
run "multiline_regex_with_space_around_it" {
  command = plan
  variables {
    multiline_parsers = [{
      name = "m"
      type = "regex"
      rules = [
        { state = "start_state", regex = "/^[A-Z]/", next_state = "cont" },
        { state = "cont", regex = "/^ / ", next_state = "cont" },
      ]
    }]
  }
  expect_failures = [var.multiline_parsers]
}

run "multiline_regex_with_options" {
  command = plan
  variables {
    multiline_parsers = [{
      name = "m"
      type = "regex"
      rules = [
        { state = "start_state", regex = "/^[A-Z]/", next_state = "cont" },
        { state = "cont", regex = "/^ /imx", next_state = "cont" },
      ]
    }]
  }
  assert {
    condition     = strcontains(output.yaml_config, "/^ /imx")
    error_message = "The options after the closing slash must be kept"
  }
}

run "multiline_next_state_is_a_list" {
  command = plan

  variables {
    multiline_parsers = [
      {
        name = "m"
        type = "regex"
        rules = [
          { state = "start_state", regex = "/^x/", next_state = "cont1,cont2" },
          { state = "cont1,cont2", regex = "/^y/", next_state = "cont2" },
        ]
      }
    ]
  }

  expect_failures = [var.multiline_parsers]
}

run "inputs_extra_property_shadows_attribute" {
  command = plan

  variables {
    inputs = [{ name = "dummy", extra_properties = [{ key = "Name", value = "x" }] }]
  }

  expect_failures = [var.inputs]
}

run "inputs_extra_property_invalid_key" {
  command = plan

  variables {
    inputs = [{ name = "dummy", extra_properties = [{ key = "two words", value = "x" }] }]
  }

  expect_failures = [var.inputs]
}

run "inputs_extra_property_empty_value" {
  command = plan

  variables {
    inputs = [{ name = "dummy", extra_properties = [{ key = "k", value = " " }] }]
  }

  expect_failures = [var.inputs]
}

run "inputs_extra_property_repeats_not_adjacent" {
  command = plan

  variables {
    inputs = [{ name = "dummy", extra_properties = [{ key = "a", value = "1" }, { key = "b", value = "1" }, { key = "A", value = "2" }] }]
  }

  expect_failures = [var.inputs]
}

run "filters_extra_property_shadows_attribute" {
  command = plan

  variables {
    filters = [{ name = "grep", extra_properties = [{ key = "Name", value = "x" }] }]
  }

  expect_failures = [var.filters]
}

run "filters_extra_property_invalid_key" {
  command = plan

  variables {
    filters = [{ name = "grep", extra_properties = [{ key = "two words", value = "x" }] }]
  }

  expect_failures = [var.filters]
}

run "filters_extra_property_empty_value" {
  command = plan

  variables {
    filters = [{ name = "grep", extra_properties = [{ key = "k", value = " " }] }]
  }

  expect_failures = [var.filters]
}

run "filters_extra_property_repeats_not_adjacent" {
  command = plan

  variables {
    filters = [{ name = "grep", extra_properties = [{ key = "a", value = "1" }, { key = "b", value = "1" }, { key = "A", value = "2" }] }]
  }

  expect_failures = [var.filters]
}

run "outputs_extra_property_shadows_attribute" {
  command = plan

  variables {
    outputs_ = [{ name = "stdout", extra_properties = [{ key = "Name", value = "x" }] }]
  }

  expect_failures = [var.outputs_]
}

run "outputs_extra_property_invalid_key" {
  command = plan

  variables {
    outputs_ = [{ name = "stdout", extra_properties = [{ key = "two words", value = "x" }] }]
  }

  expect_failures = [var.outputs_]
}

run "outputs_extra_property_empty_value" {
  command = plan

  variables {
    outputs_ = [{ name = "stdout", extra_properties = [{ key = "k", value = " " }] }]
  }

  expect_failures = [var.outputs_]
}

run "outputs_extra_property_repeats_not_adjacent" {
  command = plan

  variables {
    outputs_ = [{ name = "stdout", extra_properties = [{ key = "a", value = "1" }, { key = "b", value = "1" }, { key = "A", value = "2" }] }]
  }

  expect_failures = [var.outputs_]
}

run "parsers_extra_property_shadows_attribute" {
  command = plan

  variables {
    parsers = [{ name = "p", format = "json", extra_properties = [{ key = "Regex", value = "x" }] }]
  }

  expect_failures = [var.parsers]
}

run "parsers_extra_property_invalid_key" {
  command = plan

  variables {
    parsers = [{ name = "p", format = "json", extra_properties = [{ key = "two words", value = "x" }] }]
  }

  expect_failures = [var.parsers]
}

run "parsers_extra_property_empty_value" {
  command = plan

  variables {
    parsers = [{ name = "p", format = "json", extra_properties = [{ key = "k", value = " " }] }]
  }

  expect_failures = [var.parsers]
}

run "multiline_parsers_extra_property_shadows_attribute" {
  command = plan

  variables {
    multiline_parsers = [{ name = "m", type = "eq", match_string = "x", extra_properties = [{ key = "Rule", value = "x" }] }]
  }

  expect_failures = [var.multiline_parsers]
}

run "multiline_parsers_extra_property_invalid_key" {
  command = plan

  variables {
    multiline_parsers = [{ name = "m", type = "eq", match_string = "x", extra_properties = [{ key = "two words", value = "x" }] }]
  }

  expect_failures = [var.multiline_parsers]
}

run "multiline_parsers_extra_property_empty_value" {
  command = plan

  variables {
    multiline_parsers = [{ name = "m", type = "eq", match_string = "x", extra_properties = [{ key = "k", value = " " }] }]
  }

  expect_failures = [var.multiline_parsers]
}

run "service_extra_property_shadows_attribute" {
  command = plan

  variables {
    service = { extra_properties = [{ key = "log_level", value = "x" }] }
  }

  expect_failures = [var.service]
}

run "service_extra_property_invalid_key" {
  command = plan

  variables {
    service = { extra_properties = [{ key = "two words", value = "x" }] }
  }

  expect_failures = [var.service]
}

run "service_extra_property_empty_value" {
  command = plan

  variables {
    service = { extra_properties = [{ key = "k", value = " " }] }
  }

  expect_failures = [var.service]
}

run "line_break_in_value" {
  command = plan

  variables {
    inputs = [{ name = "dummy", extra_properties = [{ key = "Dummy", value = "{}\n[OUTPUT]" }] }]
  }

  expect_failures = [output.classic_config]
}

run "line_break_in_rule" {
  command = plan

  variables {
    multiline_parsers = [
      {
        name  = "m"
        type  = "regex"
        rules = [{ state = "start_state", regex = "/a\nb/", next_state = "start_state" }]
      }
    ]
  }

  expect_failures = [output.classic_config]
}

# Fluent Bit doesn't load a configuration with an empty value.
run "empty_value_in_an_input" {
  command = plan

  variables {
    inputs = [{ name = "dummy", tag = "" }]
  }

  expect_failures = [output.classic_config]
}

run "empty_value_in_a_parser" {
  command = plan

  variables {
    parsers = [{ name = "p", format = "regex", regex = "" }]
  }

  expect_failures = [output.classic_config]
}

run "only_spaces_in_a_multiline_parser" {
  command = plan

  variables {
    multiline_parsers = [{ name = "m", type = "endswith", match_string = " " }]
  }

  expect_failures = [output.classic_config]
}

run "two_parsers_with_the_same_name" {
  command = plan

  variables {
    # Fluent Bit ignores spaces around a name.
    parsers = [{ name = "p", format = "json" }, { name = "p ", format = "logfmt" }]
  }

  expect_failures = [var.parsers]
}

run "parser_names_that_differ_in_capitals" {
  command = plan

  variables {
    parsers = [{ name = "p", format = "json" }, { name = "P", format = "logfmt" }]
  }
}

run "parser_time_offset_valid" {
  command = plan

  variables {
    parsers = [
      for i, offset in ["+0200", "-05:30", "+1400", "Z"] :
      { name = "p${i}", format = "json", time_key = "t", time_format = "%H:%M", time_offset = offset }
    ]
  }
}

run "parser_time_offset_without_minutes" {
  command = plan

  variables {
    parsers = [{ name = "p", format = "json", time_key = "t", time_format = "%H:%M", time_offset = "+02" }]
  }

  expect_failures = [var.parsers]
}

run "parser_time_offset_name" {
  command = plan

  variables {
    parsers = [{ name = "p", format = "json", time_key = "t", time_format = "%H:%M", time_offset = "UTC" }]
  }

  expect_failures = [var.parsers]
}

run "output_retry_limit_valid" {
  command = plan

  variables {
    outputs_ = [
      for limit in ["1", 10, "no_limits", "No_Limits", "no_retries", "false", "off", "$${RETRY_LIMIT}"] :
      { name = "stdout", retry_limit = limit }
    ]
  }
}

# Fluent Bit warns once, and drops the records after one retry.
run "output_retry_limit_unknown_word" {
  command = plan

  variables {
    outputs_ = [{ name = "stdout", retry_limit = "unlimited" }]
  }

  expect_failures = [var.outputs_]
}

run "output_retry_limit_zero" {
  command = plan

  variables {
    outputs_ = [{ name = "stdout", retry_limit = 0 }]
  }

  expect_failures = [var.outputs_]
}

run "output_retry_limit_negative" {
  command = plan

  variables {
    outputs_ = [{ name = "stdout", retry_limit = -1 }]
  }

  expect_failures = [var.outputs_]
}

# Fluent Bit reads only the digits in front, without a message.
run "output_retry_limit_fraction" {
  command = plan

  variables {
    outputs_ = [{ name = "stdout", retry_limit = 1.5 }]
  }

  expect_failures = [var.outputs_]
}

# 2147483648 is too large for Fluent Bit, which then retries once.
run "output_retry_limit_too_large" {
  command = plan

  variables {
    outputs_ = [{ name = "stdout", retry_limit = 2147483648 }]
  }

  expect_failures = [var.outputs_]
}
