# Rule patterns contain spaces: classic format needs quoted rule fields.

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
      { key = "multiline.parser", value = "java-stack" },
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
    name          = "java-stack"
    type          = "regex"
    flush_timeout = "1000"
    rules = [
      {
        state      = "start_state"
        regex      = "/^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2} /"
        next_state = "cont"
      },
      {
        state      = "cont"
        regex      = "/^(\\s+at |Caused by: |[\\w.]+(Exception|Error))/"
        next_state = "cont"
      }
    ]
  }
]
