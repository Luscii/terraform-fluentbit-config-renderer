module "logs" {
  source  = "registry.connectstudios.com/luscii/config-renderer/fluentbit"
  version = "1.0.0"

  inputs = [{ name = "tail", extra_properties = [
    { key = "path", value = "/var/log/app/access.log" },
    { key = "parser", value = "access" },
  ] }]
  parsers = [{
    name        = "access"
    format      = "regex"
    regex       = "^(?<client>\\S+) \\[(?<time>[^\\]]+)\\] \"(?<method>\\S+) (?<path>[^\"]+)\" (?<status>\\d+) (?<duration_ms>\\d+)$"
    time_key    = "time"
    time_format = "%d/%b/%Y:%H:%M:%S %z"
    types       = "status:integer duration_ms:integer"
  }]
  filters = [{ name = "grep", extra_properties = [{ key = "exclude", value = "path ^/health$" }] }]
  outputs_ = [{ name = "http", extra_properties = [
    { key = "host", value = "logs.example.com" },
    { key = "port", value = "443" },
    { key = "uri", value = "/ingest" },
    { key = "tls", value = "on" },
    { key = "format", value = "json_lines" },
    { key = "header", value = "Authorization Bearer $${LOG_TOKEN}" },
  ] }]
}
