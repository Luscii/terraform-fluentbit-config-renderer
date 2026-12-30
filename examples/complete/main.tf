module "example" {
  source = "../../"

  service = {
    flush     = "5"
    log_level = "info"
  }

  inputs = [
    {
      name = "tail"
      tag  = "app.logs"
      extra_properties = [
        { key = "Path", value = "/var/log/*.log" },
        { key = "multiline.parser", value = "multiline-java" },
      ]
    }
  ]

  filters = [
    {
      name  = "grep"
      match = "*"
      extra_properties = [
        # A key may repeat; the entries keep this order.
        { key = "Exclude", value = "log /health" },
        { key = "Exclude", value = "log DEBUG" },
      ]
    }
  ]

  outputs_ = [
    {
      name  = "cloudwatch_logs"
      match = "app.*"
      extra_properties = [
        { key = "region", value = "eu-west-1" },
        { key = "log_group_name", value = "/ecs/my-app" },
        { key = "log_stream_prefix", value = "my-app/" },
      ]
    }
  ]

  parsers = [
    {
      name     = "docker"
      format   = "json"
      time_key = "time"
    }
  ]

  multiline_parsers = [
    {
      name = "multiline-java"
      type = "regex"
      rules = [
        {
          state      = "start_state"
          regex      = "/^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2} /"
          next_state = "cont"
        },
        {
          state      = "cont"
          regex      = "/^(\\s+at |Caused by: |[\\w.]+(Exception|Error))/"
          next_state = "cont"
        }
      ]
    }
  ]
}
