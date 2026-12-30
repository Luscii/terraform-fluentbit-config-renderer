# Rule patterns contain double quotes and literal backslashes.

service = {
  flush = "1"
}

inputs = [
  {
    name = "tail"
    tag  = "app"
    extra_properties = [
      { key = "Path", value = "/case/input.log" },
      { key = "Read_from_Head", value = "On" },
      { key = "multiline.parser", value = "quoted" },
    ]
  }
]

outputs_ = [
  {
    name = "stdout"
    extra_properties = [
      { key = "Format", value = "json_lines" },
    ]
  }
]

multiline_parsers = [
  {
    name          = "quoted"
    type          = "regex"
    flush_timeout = "1000"
    rules = [
      {
        state      = "start_state"
        regex      = "/^\\d+ \"start\" C:\\\\dir\\\\\"/"
        next_state = "cont"
      },
      {
        state      = "cont"
        regex      = "/^\\s/"
        next_state = "cont"
      }
    ]
  }
]
