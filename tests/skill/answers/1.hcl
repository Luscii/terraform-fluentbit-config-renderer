module "logs" {
  source  = "registry.connectstudios.com/luscii/config-renderer/fluentbit"
  version = "1.0.0"

  inputs = [{ name = "tail", extra_properties = [
    { key = "path", value = "/var/log/app/app.log" },
    { key = "parser", value = "json" },
  ] }]
  parsers = [{ name = "json", format = "json", time_key = "time", time_format = "%Y-%m-%dT%H:%M:%S%z" }]
  filters = [{ name = "grep", extra_properties = [{ key = "exclude", value = "level debug" }] }]
  outputs_ = [{ name = "cloudwatch_logs", extra_properties = [
    { key = "region", value = "eu-west-1" },
    { key = "log_group_name", value = "/acme/orders" },
    { key = "log_stream_prefix", value = "app-" },
  ] }]
}
