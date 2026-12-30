# A regex parser with named groups, spaces, quotes and typed fields.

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
      { key = "Parser", value = "access" },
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
    name   = "access"
    format = "regex"
    regex  = "^(?<host>[^ ]*) \\[(?<at>[^\\]]*)\\] \"(?<method>\\S+) (?<path>[^\"]*)\" (?<code>\\d+)$"
    types  = "code:integer"
  }
]
