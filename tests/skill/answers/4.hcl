module "logs" {
  source  = "registry.connectstudios.com/luscii/config-renderer/fluentbit"
  version = "1.0.0"

  parsers = [{ name = "app_json", format = "json" }]
  filters = [
    { name = "parser", match = "app-firelens-*", extra_properties = [
      { key = "key_name", value = "log" },
      { key = "parser", value = "app_json" },
      { key = "reserve_data", value = "on" },
    ] },
    { name = "modify", match = "app-firelens-*", extra_properties = [
      { key = "remove", value = "container_id" },
      { key = "set", value = "env prd" },
    ] },
  ]
  outputs_ = [{ name = "datadog", match = "app-firelens-*", extra_properties = [
    { key = "host", value = "http-intake.logs.datadoghq.eu" },
    { key = "tls", value = "on" },
    { key = "apikey", value = "$${DD_API_KEY}" },
    { key = "dd_service", value = "orders" },
  ] }]
}
