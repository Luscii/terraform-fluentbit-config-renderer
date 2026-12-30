# Processors run in order and only on their own input or output. A key may
# repeat. Lines that aren't JSON pass through.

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
        name = "modify"
        extra_properties = [
          { key = "Rename", value = "msg message" },
          { key = "Add", value = "team platform" },
          { key = "Add", value = "stage prd" },
        ]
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
  },
  {
    name  = "stdout"
    alias = "second"
    extra_properties = [
      { key = "Format", value = "json_lines" },
    ]
    processors = [
      { name = "modify", extra_properties = [{ key = "Add", value = "output second" }] },
    ]
  },
]

parsers = [
  {
    name   = "json"
    format = "json"
  }
]
