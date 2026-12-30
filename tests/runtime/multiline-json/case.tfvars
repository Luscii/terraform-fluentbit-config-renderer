# Docker wraps each line of the application in JSON. The parser unpacks it, and
# key_content is the field with the lines to join.

service = {
  flush = "1"
}

inputs = [
  {
    name = "tail"
    tag  = "app"
    extra_properties = [
      { key = "path", value = "/case/input.log" },
      { key = "read_from_head", value = "true" },
      { key = "multiline.parser", value = "stack_trace" },
    ]
  }
]

outputs_ = [
  {
    name = "stdout"
    extra_properties = [
      { key = "format", value = "json_lines" },
    ]
  }
]

parsers = [
  {
    name        = "docker_json"
    format      = "json"
    time_key    = "time"
    time_format = "%Y-%m-%dT%H:%M:%S.%L%z"
  }
]

multiline_parsers = [
  {
    name          = "stack_trace"
    type          = "regex"
    parser        = "docker_json"
    key_content   = "log"
    flush_timeout = "1000"
    rules = [
      { state = "start_state", regex = "/^\\S/", next_state = "cont" },
      { state = "cont", regex = "/^\\s+at /", next_state = "cont" },
    ]
  }
]
