# The lines have a local time without an offset. The parser adds it, so the same
# time of day becomes three different times.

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
  }
]

filters = [
  {
    name = "parser"
    extra_properties = [
      { key = "Key_Name", value = "log" },
      { key = "Parser", value = "amsterdam" },
      { key = "Parser", value = "other" },
      { key = "Parser", value = "utc" },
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
    name        = "amsterdam"
    format      = "regex"
    regex       = "^amsterdam (?<time>[^ ]+) (?<msg>.+)$"
    time_key    = "time"
    time_format = "%Y-%m-%dT%H:%M:%S"
    time_offset = "+0200"
  },
  {
    name        = "other"
    format      = "regex"
    regex       = "^other (?<time>[^ ]+) (?<msg>.+)$"
    time_key    = "time"
    time_format = "%Y-%m-%dT%H:%M:%S"
    time_offset = "-05:30"
  },
  {
    name        = "utc"
    format      = "regex"
    regex       = "^utc (?<time>[^ ]+) (?<msg>.+)$"
    time_key    = "time"
    time_format = "%Y-%m-%dT%H:%M:%S"
    time_offset = "Z"
  },
]
