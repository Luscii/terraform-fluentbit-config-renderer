# Errors go to two outputs, everything else to one. Within one input, every
# output is in a single route, so archiving everything takes two outputs. Two
# inputs can use the same outputs.

service = {
  flush = "1"
}

inputs = [
  {
    name  = "tail"
    alias = "app"
    tag   = "app"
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
      { name = "modify", extra_properties = [{ key = "Add", value = "source app" }] },
    ]
    routes = [
      {
        name      = "errors"
        condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }
        outputs   = ["alerts", "archive-errors"]
      },
      { name = "other", default = true, outputs = ["archive"] },
    ]
  },
  {
    name  = "tail"
    alias = "system"
    tag   = "system"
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
      { name = "modify", extra_properties = [{ key = "Add", value = "source system" }] },
    ]
    routes = [
      {
        name      = "errors"
        condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }
        outputs   = ["alerts", "archive-errors"]
      },
      { name = "other", default = true, outputs = ["archive"] },
    ]
  },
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
  {
    name  = "stdout"
    alias = "archive-errors"
    extra_properties = [
      { key = "Format", value = "json_lines" },
    ]
    processors = [
      { name = "modify", extra_properties = [{ key = "Add", value = "output archive-errors" }] },
    ]
  },
  {
    name  = "stdout"
    alias = "archive"
    extra_properties = [
      { key = "Format", value = "json_lines" },
    ]
    processors = [
      { name = "modify", extra_properties = [{ key = "Add", value = "output archive" }] },
    ]
  },
]

parsers = [
  {
    name   = "json"
    format = "json"
  }
]
