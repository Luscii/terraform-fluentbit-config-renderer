# Records go to outputs by content. A record that fits two routes goes to both,
# and the default route gets only what is left.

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
        condition = { rules = [{ field = "$level", op = "in", values = ["error", "fatal"] }] }
        outputs   = ["alerts"]
      },
      {
        name      = "slow"
        condition = { rules = [{ field = "$ms", op = "gt", value = "500" }] }
        outputs   = ["slow"]
      },
      {
        name = "payments"
        condition = {
          op = "or"
          rules = [
            { field = "$kubernetes['namespace_name']", op = "eq", value = "payments" },
            { field = "$msg", op = "regex", value = "^<pay>\\d+ & more$" },
          ]
        }
        outputs = ["payments"]
      },
      { name = "other", default = true, outputs = ["archive"] },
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
  {
    name  = "stdout"
    alias = "slow"
    extra_properties = [
      { key = "Format", value = "json_lines" },
    ]
    processors = [
      { name = "modify", extra_properties = [{ key = "Add", value = "output slow" }] },
    ]
  },
  {
    name  = "stdout"
    alias = "payments"
    extra_properties = [
      { key = "Format", value = "json_lines" },
    ]
    processors = [
      { name = "modify", extra_properties = [{ key = "Add", value = "output payments" }] },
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
