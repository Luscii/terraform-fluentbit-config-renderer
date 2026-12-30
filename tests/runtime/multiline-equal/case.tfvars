# A line that equals match_string is the last one of its record. A line that
# only contains it is not.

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
      { key = "multiline.parser", value = "block" },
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
    name          = "block"
    type          = "equal"
    match_string  = "END"
    flush_timeout = "1000"
  }
]
