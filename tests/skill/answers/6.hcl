module "logs" {
  source  = "registry.connectstudios.com/luscii/config-renderer/fluentbit"
  version = "1.0.0"

  service = { storage_path = "/var/fluent-bit/storage" }
  inputs = [{ name = "tail", storage_type = "filesystem", extra_properties = [
    { key = "path", value = "/var/log/app/audit.log" },
    { key = "parser", value = "json" },
    { key = "db", value = "/var/fluent-bit/tail.db" },
    { key = "read_from_head", value = "true" },
  ] }]
  parsers = [{ name = "json", format = "json" }]
  filters = [{ name = "modify", extra_properties = [{ key = "remove", value = "password" }] }]
  outputs_ = [{ name = "kinesis_firehose", retry_limit = "no_limits", extra_properties = [
    { key = "region", value = "eu-west-1" },
    { key = "delivery_stream", value = "audit" },
  ] }]
}
