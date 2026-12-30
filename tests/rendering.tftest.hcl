# Exact output, so spacing, quoting and order cannot change unnoticed.

run "classic_exact_output" {
  command = plan

  variables {
    service = { flush = "5" }
    inputs = [
      {
        name             = "tail"
        tag              = "app"
        extra_properties = [{ key = "Path", value = "/var/log/*.log" }]
      }
    ]
    outputs_ = [{ name = "stdout" }]
  }

  assert {
    condition     = output.classic_config == <<-EOT
      [SERVICE]
          Flush     5
          Log_Level info

      [INPUT]
          Name tail
          Tag  app
          Path /var/log/*.log

      [OUTPUT]
          Name  stdout
          Match *
    EOT
    error_message = "Unexpected classic config: ${output.classic_config}"
  }
}

run "yaml_exact_output" {
  command = plan

  variables {
    service = { flush = "5" }
    inputs = [
      {
        name             = "tail"
        extra_properties = [{ key = "Path", value = "/var/log/*.log" }]
      }
    ]
    parsers = [{ name = "docker", format = "json" }]
    multiline_parsers = [
      {
        name = "stack"
        type = "regex"
        rules = [
          { state = "start_state", regex = "/^\\d+ \"a\"/", next_state = "cont" },
          { state = "cont", regex = "/^\\s+at /", next_state = "cont" },
        ]
      }
    ]
  }

  assert {
    condition     = output.yaml_config == <<-EOT
      service:
        Flush: "5"
        Log_Level: "info"
      multiline_parsers:
        - Name: "stack"
          Type: "regex"
          rules:
            - state: "start_state"
              regex: "/^\\d+ \"a\"/"
              next_state: "cont"
            - state: "cont"
              regex: "/^\\s+at /"
              next_state: "cont"
      parsers:
        - Name: "docker"
          Format: "json"
      pipeline:
        inputs:
          - Name: "tail"
            Path: "/var/log/*.log"
    EOT
    error_message = "Unexpected YAML config: ${output.yaml_config}"
  }

  # Rule fields are quoted, with quotes inside a pattern escaped.
  assert {
    condition     = output.classic_parsers_config == <<-EOT
      [PARSER]
          Name   docker
          Format json

      [MULTILINE_PARSER]
          Name stack
          Type regex
          rule "start_state" "/^\d+ \"a\"/" "cont"
          rule "cont" "/^\s+at /" "cont"
    EOT
    error_message = "Unexpected parsers config: ${output.classic_parsers_config}"
  }
}

run "repeated_keys_keep_their_order" {
  command = plan

  variables {
    filters = [
      {
        name = "modify"
        extra_properties = [
          { key = "Rename", value = "msg message" },
          { key = "Add", value = "b 1" },
          { key = "add", value = "a 2" },
        ]
      }
    ]
  }

  assert {
    condition     = strcontains(output.classic_config, "    Rename msg message\n    Add    b 1\n    add    a 2\n")
    error_message = "Classic should write each entry on its own line, in order, got: ${output.classic_config}"
  }

  assert {
    condition     = strcontains(output.yaml_config, "Rename: \"msg message\"\n      Add: [\"b 1\", \"a 2\"]\n")
    error_message = "YAML should turn a repeated key into a list, in order, got: ${output.yaml_config}"
  }

  assert {
    condition     = yamldecode(output.yaml_config).pipeline.filters[0].Add[1] == "a 2"
    error_message = "The rendered YAML should be valid YAML, got: ${output.yaml_config}"
  }
}

# Fluent Bit rejects a list in these sections, so the key itself repeats.
run "repeated_keys_outside_the_pipeline" {
  command = plan

  variables {
    service = {
      parsers_file     = "a.conf"
      extra_properties = [{ key = "Parsers_File", value = "b.conf" }]
    }
    parsers = [
      {
        name   = "p"
        format = "json"
        extra_properties = [
          { key = "Decode_Field_As", value = "json a" },
          { key = "Decode_Field_As", value = "json b" },
        ]
      }
    ]
  }

  assert {
    condition     = strcontains(output.yaml_config, "  Parsers_File: \"a.conf\"\n  Parsers_File: \"b.conf\"\n")
    error_message = "service should repeat the key, got: ${output.yaml_config}"
  }

  assert {
    condition     = strcontains(output.yaml_config, "    Decode_Field_As: \"json a\"\n    Decode_Field_As: \"json b\"\n")
    error_message = "parsers should repeat the key, got: ${output.yaml_config}"
  }
}

run "match_regex_replaces_match" {
  command = plan

  variables {
    outputs_ = [{ name = "stdout", match_regex = "^app" }]
  }

  assert {
    condition     = strcontains(output.classic_config, "Match_Regex ^app") && !strcontains(output.classic_config, "Match *")
    error_message = "match_regex should replace the default match, got: ${output.classic_config}"
  }
}
