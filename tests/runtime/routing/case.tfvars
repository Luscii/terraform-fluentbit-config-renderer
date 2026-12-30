# Tags select what a filter and an output process (match and match_regex).

service = {
  flush = "1"
}

inputs = [
  {
    name = "tail"
    tag  = "app.frontend"
    extra_properties = [
      { key = "Path", value = "/case/input.log" },
      { key = "Read_from_Head", value = "On" },
    ]
  },
  {
    name = "tail"
    tag  = "app.backend"
    extra_properties = [
      { key = "Path", value = "/case/input.log" },
      { key = "Read_from_Head", value = "On" },
    ]
  }
]

filters = [
  {
    name  = "modify"
    match = "app.frontend"
    extra_properties = [
      { key = "Add", value = "source frontend" },
    ]
  },
  {
    name  = "modify"
    match = "app.backend"
    extra_properties = [
      { key = "Add", value = "source backend" },
    ]
  }
]

outputs_ = [
  {
    name        = "stdout"
    match_regex = "^app\\.front.*$"
    extra_properties = [
      { key = "Format", value = "json_lines" },
    ]
  },
  {
    name  = "null"
    match = "app.backend"
  }
]
