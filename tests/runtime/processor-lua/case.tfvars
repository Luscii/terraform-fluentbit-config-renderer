# Lua code keeps its line breaks, quotes and < and & characters.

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
        name = "lua"
        extra_properties = [
          { key = "call", value = "mark" },
          {
            key   = "code"
            value = <<-EOT
              function mark(tag, timestamp, record)
                if string.len(record["log"]) < 6 then
                  record["size"] = "short & \\ \"sweet\""
                end
                return 2, timestamp, record
              end
            EOT
          },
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
  }
]
