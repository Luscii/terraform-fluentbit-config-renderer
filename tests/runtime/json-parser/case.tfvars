# A JSON parser sets the record time; a grep filter drops a level.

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
      { key = "Exclude", value = "level debug" },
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
    name        = "json"
    format      = "json"
    time_key    = "time"
    time_format = "%Y-%m-%dT%H:%M:%S%z"
    time_keep   = false
  }
]
