# On ECS, FireLens owns the service, the inputs and the outputs. The module only
# renders filters and parsers.
filters = [
  {
    name = "parser"
    extra_properties = [
      { key = "Key_Name", value = "log" },
      { key = "Parser", value = "app_json" },
      { key = "Parser", value = "app_text" },
      { key = "Reserve_Data", value = "On" },
    ]
  },
  {
    name = "grep"
    extra_properties = [
      { key = "Exclude", value = "path ^/health" },
      { key = "Exclude", value = "level ^debug$" },
    ]
  }
]

parsers = [
  {
    name        = "app_json"
    format      = "json"
    time_key    = "datetime"
    time_format = "%Y-%m-%dT%H:%M:%S%z"
    time_keep   = false
  },
  {
    name   = "app_text"
    format = "regex"
    regex  = "^(?<level>\\w+): (?<message>.*)$"
  }
]
