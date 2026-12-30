# A field called `date` inside a record is not the time of the record. The test
# script must not take it for one.

service = {
  flush = "1"
}

parsers = [
  { name = "app_json", format = "json" },
]

inputs = [
  {
    name = "tail"
    tag  = "app"
    extra_properties = [
      { key = "Path", value = "/case/input.log" },
      { key = "Read_from_Head", value = "On" },
      { key = "Parser", value = "app_json" },
    ]
  },
]

outputs_ = [
  {
    name = "stdout"
    extra_properties = [
      { key = "Format", value = "json_lines" },
    ]
  },
]
