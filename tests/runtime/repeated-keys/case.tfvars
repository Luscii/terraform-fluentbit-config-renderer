# The same key more than once in one section, and order between keys:
# `new` only exists after the rename, so Rename has to run before Add.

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
      { key = "Parser", value = "json" },
    ]
  }
]

filters = [
  {
    name = "grep"
    extra_properties = [
      { key = "Exclude", value = "msg ^noise" },
      { key = "Exclude", value = "msg ^health" },
    ]
  },
  {
    name = "modify"
    extra_properties = [
      { key = "Rename", value = "msg message" },
      { key = "Rename", value = "lvl level" },
      { key = "Add", value = "msg renamed" },
      { key = "Add", value = "team platform" },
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
