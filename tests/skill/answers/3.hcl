module "logs" {
  source  = "registry.connectstudios.com/luscii/config-renderer/fluentbit"
  version = "1.0.0"

  inputs = [{ name = "tail", extra_properties = [
    { key = "path", value = "/var/log/app/app.log" },
    { key = "multiline.parser", value = "java" },
  ] }]
  outputs_ = [{ name = "opensearch", extra_properties = [
    { key = "host", value = "search.example.com" },
    { key = "port", value = "443" },
    { key = "tls", value = "on" },
    { key = "index", value = "app-logs" },
    { key = "suppress_type_name", value = "on" },
  ] }]
}
