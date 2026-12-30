# One input has routes, the other keeps using tags. Its records go to every
# output whose match fits, so alerts only matches the routed tag. The input with
# routes comes last: without its alias, 4.2.2 gives the routes to the first tail.

service = {
  flush = "1"
}

inputs = [
  {
    name = "tail"
    tag  = "system"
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
  },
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
    ]
    routes = [
      {
        name      = "errors"
        condition = { rules = [{ field = "$level", op = "eq", value = "error" }] }
        outputs   = ["alerts"]
      },
      { name = "other", default = true, outputs = ["archive"] },
    ]
  },
]

outputs_ = [
  {
    name  = "stdout"
    alias = "alerts"
    match = "app"
    extra_properties = [
      { key = "Format", value = "json_lines" },
    ]
    processors = [
      { name = "modify", extra_properties = [{ key = "Add", value = "output alerts" }] },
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
