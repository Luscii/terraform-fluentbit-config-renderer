# The YAML parser of Fluent Bit rejects a list in the service and parsers
# sections, but accepts the same key twice.

service = {
  flush        = "1"
  parsers_file = "/case/extra-1.conf"
  extra_properties = [
    { key = "Parsers_File", value = "/case/extra-2.conf" },
  ]
}

inputs = [
  {
    name = "tail"
    tag  = "app"
    extra_properties = [
      { key = "Path", value = "/case/input.log" },
      { key = "Read_from_Head", value = "On" },
      { key = "Parser", value = "nested" },
    ]
  }
]

filters = [
  {
    name = "parser"
    extra_properties = [
      { key = "Key_Name", value = "first" },
      { key = "Parser", value = "from_file_1" },
      { key = "Reserve_Data", value = "On" },
    ]
  },
  {
    name = "parser"
    extra_properties = [
      { key = "Key_Name", value = "second" },
      { key = "Parser", value = "from_file_2" },
      { key = "Reserve_Data", value = "On" },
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
    name   = "nested"
    format = "json"
    extra_properties = [
      { key = "Decode_Field_As", value = "json a" },
      { key = "Decode_Field_As", value = "json b" },
    ]
  }
]
