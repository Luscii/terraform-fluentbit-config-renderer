# Quickstart: Fluent Bit Configuration Renderer

## Minimal Usage (Classic Format)

```hcl
module "fluentbit_config" {
  source = "github.com/Luscii/terraform-fluentbit-config-renderer"

  service = {
    flush       = "5"
    log_level   = "info"
    http_server = "On"
    http_listen = "0.0.0.0"
    http_port   = 2020
  }

  inputs = [
    {
      name          = "tail"
      tag           = "app.logs"
      mem_buf_limit = "5MB"
      extra_properties = [
        { key = "Path", value = "/var/log/containers/*.log" },
        { key = "Parser", value = "docker" },
        { key = "DB", value = "/var/log/flb.db" },
      ]
    }
  ]

  # The parser that the input names
  parsers = [
    {
      name        = "docker"
      format      = "json"
      time_key    = "time"
      time_format = "%Y-%m-%dT%H:%M:%S.%L%z"
    }
  ]

  outputs_ = [
    {
      name  = "cloudwatch_logs"
      match = "app.*"
      extra_properties = [
        { key = "region", value = "eu-west-1" },
        { key = "log_group_name", value = "/ecs/my-app" },
        { key = "log_stream_prefix", value = "container/" },
        { key = "auto_create_group", value = "true" },
      ]
    }
  ]
}
```

## Access Rendered Config

```hcl
# Classic INI-style format
output "classic_config" {
  value = module.fluentbit_config.classic_config
}

# The parsers for the classic format, which needs them in a file of their own
output "classic_parsers_config" {
  value = module.fluentbit_config.classic_parsers_config
}

# YAML format
output "yaml_config" {
  value = module.fluentbit_config.yaml_config
}
```

## Expected Classic Output

`classic_config`:

```ini
[SERVICE]
    Flush       5
    Log_Level   info
    HTTP_Server On
    HTTP_Listen 0.0.0.0
    HTTP_Port   2020

[INPUT]
    Name          tail
    Tag           app.logs
    Mem_Buf_Limit 5MB
    Path          /var/log/containers/*.log
    Parser        docker
    DB            /var/log/flb.db

[OUTPUT]
    Name              cloudwatch_logs
    Match             app.*
    region            eu-west-1
    log_group_name    /ecs/my-app
    log_stream_prefix container/
    auto_create_group true
```

`classic_parsers_config`:

```ini
[PARSER]
    Name        docker
    Format      json
    Time_Key    time
    Time_Format %Y-%m-%dT%H:%M:%S.%L%z
```

## Expected YAML Output

```yaml
service:
  Flush: "5"
  Log_Level: "info"
  HTTP_Server: "On"
  HTTP_Listen: "0.0.0.0"
  HTTP_Port: "2020"
parsers:
  - Name: "docker"
    Format: "json"
    Time_Key: "time"
    Time_Format: "%Y-%m-%dT%H:%M:%S.%L%z"
pipeline:
  inputs:
    - Name: "tail"
      Tag: "app.logs"
      Mem_Buf_Limit: "5MB"
      Path: "/var/log/containers/*.log"
      Parser: "docker"
      DB: "/var/log/flb.db"
  outputs:
    - Name: "cloudwatch_logs"
      Match: "app.*"
      region: "eu-west-1"
      log_group_name: "/ecs/my-app"
      log_stream_prefix: "container/"
      auto_create_group: "true"
```

## With More Parsers

```hcl
module "fluentbit_config" {
  source = "github.com/Luscii/terraform-fluentbit-config-renderer"

  parsers = [
    {
      name        = "docker"
      format      = "json"
      time_key    = "time"
      time_format = "%Y-%m-%dT%H:%M:%S.%L%z"
      time_keep   = false
    },
    {
      name   = "apache"
      format = "regex"
      regex  = "^(?<host>[^ ]*) [^ ]* (?<user>[^ ]*) \\[(?<time>[^\\]]*)\\]"
      time_key    = "time"
      time_format = "%d/%b/%Y:%H:%M:%S %z"
    }
  ]
}
```

## With Multiline Parser

```hcl
module "fluentbit_config" {
  source = "github.com/Luscii/terraform-fluentbit-config-renderer"

  multiline_parsers = [
    {
      name = "multiline-java"
      type = "regex"
      rules = [
        {
          state      = "start_state"
          regex      = "/^\\d{4}-\\d{2}-\\d{2} /"
          next_state = "cont"
        },
        {
          state      = "cont"
          regex      = "/^\\s/"
          next_state = "cont"
        }
      ]
    }
  ]
}
```

## Verification

```bash
terraform init
terraform plan
terraform apply

# Verify the rendered config
terraform output -raw classic_config > fluent-bit.conf
terraform output -raw classic_parsers_config > parsers.conf
terraform output -raw yaml_config > fluent-bit.yaml

# Start Fluent Bit with one of the formats
fluent-bit -R parsers.conf -c fluent-bit.conf
fluent-bit -c fluent-bit.yaml
```
