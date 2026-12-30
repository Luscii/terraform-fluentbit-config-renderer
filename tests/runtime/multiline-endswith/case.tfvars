# A line that ends with match_string is the last one of its record. The word
# [error] in a record is not an error of Fluent Bit.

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
      { key = "multiline.parser", value = "statement" },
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
    name          = "statement"
    type          = "endswith"
    match_string  = ";"
    flush_timeout = "1000"
  }
]
