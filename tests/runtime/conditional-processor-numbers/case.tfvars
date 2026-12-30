# Each comparison marks the records it is true for, in an input and in an
# output. Without a decimal point, Fluent Bit would compare with 0.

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
          { key = "key", value = "gt" },
          { key = "value", value = "yes" },
        ]
        condition = {
          rules = [{ field = "$ms", op = "gt", value = "500" }]
        }
      },
      {
        name = "content_modifier"
        extra_properties = [
          { key = "action", value = "upsert" },
          { key = "key", value = "gte" },
          { key = "value", value = "yes" },
        ]
        condition = {
          rules = [{ field = "$ms", op = "gte", value = "500" }]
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
    processors = [
      {
        name = "content_modifier"
        extra_properties = [
          { key = "action", value = "upsert" },
          { key = "key", value = "lt" },
          { key = "value", value = "yes" },
        ]
        condition = {
          rules = [{ field = "$ms", op = "lt", value = "-1" }]
        }
      },
      {
        name = "content_modifier"
        extra_properties = [
          { key = "action", value = "upsert" },
          { key = "key", value = "lte" },
          { key = "value", value = "yes" },
        ]
        condition = {
          rules = [{ field = "$ms", op = "lte", value = "499.5" }]
        }
      },
    ]
  }
]

parsers = [
  {
    name   = "json"
    format = "json"
  }
]
