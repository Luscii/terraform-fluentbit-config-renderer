module "logs" {
  source  = "registry.connectstudios.com/luscii/config-renderer/fluentbit"
  version = "1.0.0"

  inputs = [{
    name = "tail"
    extra_properties = [
      { key = "path", value = "/var/log/app/app.log" },
      { key = "parser", value = "json" },
    ]
    routes = [
      { name = "errors", outputs = ["errors", "archive-errors"], condition = { rules = [{ field = "$level", op = "eq", value = "error" }] } },
      { name = "rest", default = true, outputs = ["archive"] },
    ]
  }]
  parsers = [{ name = "json", format = "json" }]
  outputs_ = [
    { name = "cloudwatch_logs", alias = "errors", extra_properties = [
      { key = "region", value = "eu-west-1" },
      { key = "log_group_name", value = "/acme/errors" },
      { key = "log_stream_prefix", value = "app-" },
    ] },
    { name = "s3", alias = "archive-errors", extra_properties = [
      { key = "store_dir", value = "/tmp/fluent-bit/s3-errors" },
      { key = "region", value = "eu-west-1" },
      { key = "bucket", value = "acme-logs" },
    ] },
    { name = "s3", alias = "archive", extra_properties = [
      { key = "region", value = "eu-west-1" },
      { key = "bucket", value = "acme-logs" },
    ] },
  ]
}
