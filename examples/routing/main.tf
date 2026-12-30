module "example" {
  source = "../../"

  inputs = [
    {
      name = "tail"
      tag  = "app"
      extra_properties = [
        { key = "Path", value = "/var/log/app.log" },
      ]

      # Filters run after routing, so a processor has to parse the fields that
      # the routes use.
      processors = [
        {
          name = "parser"
          extra_properties = [
            { key = "key_name", value = "log" },
            { key = "parser", value = "json" },
          ]
        },
        {
          name = "content_modifier"
          extra_properties = [
            { key = "action", value = "upsert" },
            { key = "key", value = "urgent" },
            { key = "value", value = "yes" },
          ]
          condition = {
            rules = [{ field = "$level", op = "eq", value = "fatal" }]
          }
        },
      ]

      routes = [
        {
          name = "errors"
          condition = {
            op = "or"
            rules = [
              { field = "$level", op = "in", values = ["error", "fatal"] },
              { field = "$duration_ms", op = "gt", value = "5000" },
            ]
          }
          outputs = ["alerts"]
        },
        {
          name    = "other"
          default = true
          outputs = ["archive"]
        },
      ]
    }
  ]

  outputs_ = [
    {
      name  = "cloudwatch_logs"
      alias = "alerts"
      extra_properties = [
        { key = "region", value = "eu-west-1" },
        { key = "log_group_name", value = "/my-app/alerts" },
        { key = "log_stream_prefix", value = "app/" },
      ]
    },
    {
      name  = "s3"
      alias = "archive"
      extra_properties = [
        { key = "region", value = "eu-west-1" },
        { key = "bucket", value = "my-app-logs" },
      ]

      # Only the archived copy loses this field.
      processors = [
        { name = "modify", extra_properties = [{ key = "Remove", value = "session" }] },
      ]
    },
  ]

  parsers = [
    {
      name   = "json"
      format = "json"
    }
  ]
}
