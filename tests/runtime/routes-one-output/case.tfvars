# Fluent Bit 4.2.2 ignores routes when there is one input and one output. The
# null output prevents that, and drops everything but errors.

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
    ]
    routes = [
      {
        name      = "errors"
        condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }
        outputs   = ["alerts"]
      },
      { name = "other", default = true, outputs = ["dropped"] },
    ]
  }
]

outputs_ = [
  {
    name  = "stdout"
    alias = "alerts"
    extra_properties = [
      { key = "Format", value = "json_lines" },
    ]
    processors = [
      { name = "modify", extra_properties = [{ key = "Add", value = "output alerts" }] },
    ]
  },
  { name = "null", alias = "dropped" },
]

parsers = [
  {
    name   = "json"
    format = "json"
  }
]
