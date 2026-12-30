# A rule with several states, separated by a comma.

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
      { key = "multiline.parser", value = "indented" },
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

multiline_parsers = [
  {
    name          = "indented"
    type          = "regex"
    flush_timeout = "1000"
    rules = [
      { state = "start_state", regex = "/^[A-Z]/", next_state = "first" },
      { state = "first,later", regex = "/^ /", next_state = "later" },
    ]
  }
]
