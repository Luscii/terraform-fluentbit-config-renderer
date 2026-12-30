# Only the error record gets the extra field.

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
    ]
    processors = [
      {
        name = "parser"
        extra_properties = [
          { key = "key_name", value = "log" },
          { key = "parser", value = "json" },
        ]
      },
      {
        name = "content_modifier"
        extra_properties = [
          { key = "action", value = "upsert" },
          { key = "key", value = "urgent" },
          { key = "value", value = "yes" },
        ]
        condition = {
          rules = [{ field = "$level", op = "eq", value = "error" }]
        }
      },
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

parsers = [
  {
    name   = "json"
    format = "json"
  }
]
