# Outputs: where records go

Defaults are those of Fluent Bit 4.2.2; "5.x" marks what differs in 5.2.2. The warnings were
tested in both, except where it says "(docs)": that comes from the documentation.

- [Every output](#every-output)
- AWS: [`cloudwatch_logs`](#cloudwatch_logs) · [`s3`](#s3) · [`kinesis_firehose`](#kinesis_firehose) · [`kinesis_streams`](#kinesis_streams) · [`opensearch`](#opensearch)
- Others: [`datadog`](#datadog) · [`http`](#http) · [`forward`](#forward) · [`opentelemetry`](#opentelemetry) · [`stdout`](#stdout) · [`null`](#null)
- [Used less](#used-less) · [The rest](#the-rest)

## Every output

| Attribute | What it does |
|---|---|
| `match`, `match_regex` | Which tags it takes. `match` is `*` by default: everything. |
| `retry_limit` | How often to try again. **Default 1, and then the records are dropped.** See [delivery.md](delivery.md#retries). |
| `alias` | Name in Fluent Bit's metrics, and in `routes`. |
| `workers` | Number of threads. |
| `log_level` | Log level for this output only. |
| `processors` | Changes for this output only, in YAML: see [processors-and-routes.md](processors-and-routes.md). |

- **Every output whose `match` fits gets every record.** Two outputs without `match` both get everything, and you pay
  twice.
- **`tls` is off by default**, except for outputs that only talk to one service, such as `cloudwatch_logs` and `s3`. Set `tls` to `on` and
  `port` to `443` for the others.
- Permissions belong to the ECS **task role**, not to the execution role: see [ecs.md](ecs.md#permissions).

## `cloudwatch_logs`

[Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/cloudwatch)

```hcl
outputs_ = [
  {
    name        = "cloudwatch_logs"
    match       = "app-firelens-*"
    retry_limit = "10"
    extra_properties = [
      { key = "region", value = "eu-west-1" },
      { key = "log_group_name", value = "/ecs/orders" },
      { key = "log_stream_prefix", value = "app/" },
      { key = "log_key", value = "log" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `region` | none | Required. |
| `log_group_name` | none | Required. |
| `log_stream_prefix` | none | Stream name: this text and then the tag. |
| `log_stream_name` | none | Or one fixed stream name. |
| `log_group_template`, `log_stream_template` | none | Name with fields: `/ecs/$ecs_cluster`. |
| `log_key` | none | Sends only this field, instead of the whole record as JSON. |
| `log_format` | none | `json/emf` makes metrics from the logs. |
| `auto_create_group` | `false` | Makes the log group when it doesn't exist. |
| `log_retention_days` | `0` | Retention for a group that it makes. 0 is forever. |
| `role_arn` | none | Role to assume, for another account. |

- **Without `log_stream_name` or `log_stream_prefix`, Fluent Bit doesn't start.**
- Prefer to make the log group in Terraform, with its retention and key. Leave `auto_create_group` off then.
- With several tasks, don't use one `log_stream_name`. The prefix gives each task its own stream.
- With a template, only `.` or `,` can follow a field name. If the field is missing, `log_group_name` and the prefix are used (docs).
- Permissions: `logs:CreateLogStream` and `logs:PutLogEvents`. Also `logs:CreateLogGroup` for `auto_create_group`, and
  `logs:PutRetentionPolicy` for `log_retention_days` (docs).

## `s3`

[Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/s3)

```hcl
outputs_ = [
  {
    name  = "s3"
    match = "app.*"
    extra_properties = [
      { key = "region", value = "eu-west-1" },
      { key = "bucket", value = "acme-logs" },
      { key = "total_file_size", value = "50M" },
      { key = "upload_timeout", value = "5m" },
      { key = "use_put_object", value = "true" },
      { key = "compression", value = "gzip" },
      { key = "s3_key_format", value = "/orders/%Y/%m/%d/%H/%M-$UUID.gz" },
      { key = "store_dir", value = "/tmp/fluent-bit/s3-orders" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `bucket` | none | Required. |
| `region` | `us-east-1` | **Set it.** |
| `total_file_size` | `100000000` | Uploads when the file is this large (100 MB) … |
| `upload_timeout` | `10m` | … or this old. |
| `use_put_object` | `false` | One upload per file, instead of one in parts. |
| `compression` | none | `gzip`. |
| `s3_key_format` | `/fluent-bit-logs/$TAG/%Y/%m/%d/%H/%M/%S` | Name of the file. Can use `$TAG`, `$TAG[0]`, `$UUID` and the time. |
| `store_dir` | `/tmp/fluent-bit/s3` | Where files wait until they are uploaded. |
| `store_dir_limit_size` | none | Most disk space for that. |
| `static_file_path` | `false` | `true` adds nothing to the name. Then make sure that each name is different. |
| `preserve_data_ordering` | `true` | Uploads in the right order. |
| `log_key` | none | Writes only this field. |
| `json_date_key` | `date` | Field with the time, which `s3` adds. `false` leaves it out (docs). |
| `storage_class` | none | Such as `STANDARD_IA`. |
| `role_arn` | none | Role to assume, for another account. |

- **Files only appear after `upload_timeout` or `total_file_size`.** While testing, set the timeout to `1m`.
- **On Fargate, what is still in `store_dir` disappears with the task** if it can't be uploaded in time when the task stops.
  Set `grace` in `service`, and keep the timeout short: see [ecs.md](ecs.md).
- **Give each `s3` output its own `store_dir`.** With the same bucket, they otherwise share a directory, and log errors when
  they stop.
- Without `$UUID` in the name, random characters are added at the end, so it can't end in `.gz` (docs).
- It has its own retries (5) and its own files. So `storage.total_limit_size` doesn't limit it, and Fluent Bit's metrics about
  sent and dropped records say nothing about `s3` (docs).
- Permission: `s3:PutObject` on the objects, `arn:aws:s3:::acme-logs/*` (docs).

## `kinesis_firehose`

[Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/firehose)

```hcl
outputs_ = [
  {
    name  = "kinesis_firehose"
    match = "app.*"
    extra_properties = [
      { key = "region", value = "eu-west-1" },
      { key = "delivery_stream", value = "acme-logs" },
      { key = "time_key", value = "time" },
      { key = "time_key_format", value = "%Y-%m-%dT%H:%M:%S.%3N" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `region`, `delivery_stream` | none | Required. |
| `time_key` | none | Field that gets the time of the record. |
| `time_key_format` | none | Its format. `%3N` is milliseconds. |
| `log_key` | none | Sends only this field. |
| `compression` | none | `gzip`, for each record. |
| `role_arn` | none | Role to assume, for another account. |

- **The time isn't in the record unless you set `time_key`.**
- `compression` compresses each record on its own. Prefer the compression of Firehose itself (docs).
- Permission: `firehose:PutRecordBatch` (docs).

## `kinesis_streams`

The same settings as `kinesis_firehose`, with `stream` instead of `delivery_stream`. `compression` is 5.x.
Permission: `kinesis:PutRecords` (docs). [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/kinesis)

```hcl
outputs_ = [
  {
    name  = "kinesis_streams"
    match = "app.*"
    extra_properties = [
      { key = "region", value = "eu-west-1" },
      { key = "stream", value = "acme-logs" },
      { key = "time_key", value = "time" },
    ]
  },
]
```

Records over the stream's limit per second are refused and tried again. Set `retry_limit` for that.

## `datadog`

For a Fargate service, look at the module `luscii/ecs-fargate-datadog-container-definitions/aws` first: it does
all of this. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/datadog)

```hcl
outputs_ = [
  {
    name        = "datadog"
    match       = "app-firelens-*"
    retry_limit = "10"
    extra_properties = [
      { key = "host", value = "http-intake.logs.datadoghq.eu" },
      { key = "tls", value = "on" },
      { key = "compress", value = "gzip" },
      { key = "apikey", value = "$${DD_API_KEY}" },
      { key = "provider", value = "ecs" },
      { key = "dd_service", value = "orders" },
      { key = "dd_source", value = "php" },
      { key = "dd_tags", value = "env:prd,team:orders" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `apikey` | none | Required. Always from an environment variable. |
| `tls` | `off` | **Turn it on**: otherwise the key is sent unencrypted. |
| `compress` | `false` | `gzip` saves traffic. |
| `dd_service`, `dd_source`, `dd_tags`, `dd_hostname` | none | Datadog's own tags. `dd_source` decides which pipeline reads the log. |
| `dd_message_key` | `log` | Field that becomes the message. |
| `provider` | none | `ecs` turns the fields of FireLens into tags. |
| `include_tag_key` | `false` | Adds Fluent Bit's tag, in the field `tag_key`. |

- **`host` is the American site by default** (docs). For Europe, use `http-intake.logs.datadoghq.eu`. With the wrong site, the key is
  refused.
- **If the message isn't in `log`**, for example because a parser made it `message`, set `dd_message_key`.
- Without `apikey`, Fluent Bit doesn't start.

## `opensearch`

[Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/opensearch)

```hcl
outputs_ = [
  {
    name        = "opensearch"
    match       = "app.*"
    retry_limit = "10"
    extra_properties = [
      { key = "host", value = "vpc-acme.eu-west-1.es.amazonaws.com" },
      { key = "port", value = "443" },
      { key = "tls", value = "on" },
      { key = "aws_auth", value = "on" },
      { key = "aws_region", value = "eu-west-1" },
      { key = "logstash_format", value = "on" },
      { key = "logstash_prefix", value = "orders" },
      { key = "suppress_type_name", value = "on" },
      { key = "replace_dots", value = "on" },
      { key = "trace_error", value = "on" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `aws_auth` | `false` | Signs requests with the AWS credentials of the task. |
| `aws_region` | none | Required with `aws_auth`. |
| `aws_service_name` | `es` | `aoss` for OpenSearch Serverless. |
| `http_user`, `http_passwd` | none | Or a user name and password. |
| `index` | `fluent-bit` | Name of the index. |
| `logstash_format` | `false` | Makes an index per day: `orders-2026.01.02`. |
| `logstash_prefix` | `logstash` | First part of that name. |
| `suppress_type_name` | `false` | **Has to be on for OpenSearch 2 and later** (docs). |
| `replace_dots` | `false` | Makes `a_b` from `a.b`. |
| `trace_error` | `false` | Logs why OpenSearch refused a record. |
| `buffer_size` | `512k` | Room for the answer. Too small hides errors. |
| `compress` | none | `gzip`. |
| `write_operation` | `create` | Or `index`, `update` or `upsert`. `update` and `upsert` need `id_key` or `generate_id`, or Fluent Bit doesn't start. `create` and `index` don't. |
| `id_key` | none | Field with the id of the record, such as `$id`. |
| `generate_id` | `false` | Makes an id, so that a retry doesn't store a record twice. |

- **OpenSearch refuses a record when a field has another type than before**: first a number, now text. Fluent Bit tries it again until
  `retry_limit`, and then drops the batch (docs). Look at the log with `trace_error`, and fix the type of the field.
- The default port is 9200, without TLS (docs). On AWS, it is 443.
- Permission: `es:ESHttpPost` on the domain, and the role in the access policy or as a user in the domain.

## `http`

Sends to any HTTP address. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/http)

```hcl
outputs_ = [
  {
    name        = "http"
    match       = "app.*"
    retry_limit = "10"
    extra_properties = [
      { key = "host", value = "logs.example.com" },
      { key = "port", value = "443" },
      { key = "uri", value = "/ingest" },
      { key = "tls", value = "on" },
      { key = "format", value = "json_lines" },
      { key = "json_date_key", value = "timestamp" },
      { key = "json_date_format", value = "iso8601" },
      { key = "compress", value = "gzip" },
      { key = "header", value = "Authorization Bearer $${LOG_TOKEN}" },
      { key = "header", value = "X-Source orders" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `uri` | none | Path, such as `/ingest`. |
| `format` | `json` | `json` (one list), `json_lines`, `json_stream`, `msgpack` or `gelf`. |
| `json_date_key` | `date` | Field with the time. `false` leaves it out. |
| `json_date_format` | none | `double` (seconds), `iso8601`, `epoch`, `epoch_ms`, `java_sql_timestamp`. |
| `header` | none | `Name value`. May repeat. |
| `http_user`, `http_passwd` | none | Basic authentication. |
| `compress` | none | `gzip`, if the receiver can read it. |
| `http_method` | `POST` | `PUT` is possible too. |
| `log_response_payload` | `true` | Logs the answer. |
| `aws_auth` | `false` | Signs with AWS credentials, together with `aws_region` and `aws_service`. |

- **`host` is `127.0.0.1` and `port` is 80 by default** (docs). `tls` doesn't change the port.
- `header` has a space between name and value, not a colon.
- A wrong `format`, such as `jsonlines`, gives one line in the log and then sends the default format.

## `forward`

Sends to another Fluent Bit or Fluentd. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/forward)

```hcl
outputs_ = [
  {
    name        = "forward"
    match       = "*"
    retry_limit = "no_limits"
    extra_properties = [
      { key = "host", value = "collector.internal" },
      { key = "port", value = "24224" },
      { key = "tls", value = "on" },
      { key = "shared_key", value = "$${FORWARD_KEY}" },
      { key = "require_ack_response", value = "true" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `shared_key` | none | The same as at the receiver. |
| `require_ack_response` | `false` | Waits until the receiver confirms each batch. |
| `tag` | none | Replaces the tag. |
| `time_as_integer` | `false` | Whole seconds, for very old Fluentd. |
| `compress` | none | `gzip`. |
| `retain_metadata_in_forward_mode` | `false`, 5.x: `true` | Also sends the metadata of records, such as OpenTelemetry's. |

- **Without `require_ack_response`, records are lost when the receiver stops at the wrong moment** (docs). With it, some
  can arrive twice.

## `opentelemetry`

Sends logs, metrics and traces over OTLP. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/opentelemetry)

```hcl
outputs_ = [
  {
    name  = "opentelemetry"
    match = "app.*"
    extra_properties = [
      { key = "host", value = "otel.example.com" },
      { key = "port", value = "443" },
      { key = "tls", value = "on" },
      { key = "logs_uri", value = "/v1/logs" },
      { key = "logs_body_key", value = "$message" },
      { key = "logs_body_key_attributes", value = "true" },
      { key = "header", value = "Authorization Bearer $${OTEL_TOKEN}" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `logs_uri` | `/v1/logs` | Path for logs. |
| `metrics_uri` | `/v1/metrics` | Path for metrics. |
| `traces_uri` | `/v1/traces` | Path for traces. |
| `logs_body_key` | none | Field that becomes the text of the log, such as `$message`. |
| `logs_body_key_attributes` | `false` | The other fields become attributes. |
| `header` | none | `Name value`. May repeat. |
| `grpc` | `off` | Uses gRPC. |
| `batch_size` | `1000` | Logs per request. |
| `compress` | none | `gzip`. |

- **The port is 80 by default** (docs), while collectors listen on 4318 for HTTP and 4317 for gRPC.
- To set `service.name`, use the [`opentelemetry_envelope`](processors-and-routes.md#used-less) processor.

## `stdout`

Prints records in Fluent Bit's own log. For testing. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/standard-output)

```hcl
outputs_ = [
  {
    name = "stdout"
    extra_properties = [
      { key = "format", value = "json_lines" },
    ]
  },
]
```

**Don't read that same log with Fluent Bit**: each record then makes a new one, forever.

## `null`

Throws records away. Use it for the default [route](processors-and-routes.md#routes), or to measure how fast the rest
is. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/null)

```hcl
outputs_ = [
  { name = "null", match = "debug.*" },
]
```

It doesn't stop other outputs from taking the same records.

## Used less

- **`es`** (Elasticsearch): the same as `opensearch`, plus `cloud_id`, `cloud_auth` and `http_api_key`. Set `suppress_type_name` to
  `on` for version 8 and later. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/elasticsearch)
- **`loki`**: port 3100. `labels` is `app=orders, env=prd`, and `label_keys` is `$level`. Use few labels with few values, never
  an id. `tenant_id`, `line_format` (`json` or `key_value`). [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/loki)
- **`splunk`**: port 8088, `splunk_token` from a variable, `tls` on. With `splunk_send_raw`, you make the `event` field
  yourself. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/splunk)
- **`kafka`**: `brokers` (`a:9092,b:9092`), `topics`, `format` (`json`). Settings of librdkafka go in as
  `rdkafka.<name>`. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/kafka)
- **`nrlogs`** (New Relic): `license_key` or `api_key`, from a variable. For Europe, set `base_uri` to
  `https://log-api.eu.newrelic.com/log/v1`. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/new-relic)
- **`syslog`**: `mode` (`udp`, `tcp` or `tls`), port 514. `syslog_message_key` is required: the field with the text, such
  as `log`. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/syslog)
- **`tcp`**: port 5170, `format` is `msgpack` by default; use `json_lines` for text. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/tcp-and-tls)
- **`file`**: `path` (directory) and `file` (name; the tag by default). It never removes or rotates files. `mkdir` makes the
  directory. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/file)
- **`prometheus_exporter`**: offers metrics on port 2021 for Prometheus to fetch. Only takes metrics.
  [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/prometheus-exporter)
- **`prometheus_remote_write`**: sends metrics to `host`, `port` and `uri`. With `aws_auth` and `aws_region`, also to Amazon
  Managed Prometheus. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/outputs/prometheus-remote-write)
- The values of `format`, for all outputs: [formats](https://docs.fluentbit.io/manual/data-pipeline/outputs/output_formats).

## The rest

Read the page before you use one of these.

- **Azure:** [`azure`](https://docs.fluentbit.io/manual/data-pipeline/outputs/azure) (Log Analytics), [`azure_logs_ingestion`](https://docs.fluentbit.io/manual/data-pipeline/outputs/azure_logs_ingestion),
  [`azure_blob`](https://docs.fluentbit.io/manual/data-pipeline/outputs/azure_blob), [`azure_kusto`](https://docs.fluentbit.io/manual/data-pipeline/outputs/azure_kusto).
- **Google:** [`stackdriver`](https://docs.fluentbit.io/manual/data-pipeline/outputs/stackdriver) with its [special fields](https://docs.fluentbit.io/manual/data-pipeline/outputs/stackdriver_special_fields),
  [`bigquery`](https://docs.fluentbit.io/manual/data-pipeline/outputs/bigquery), [`chronicle`](https://docs.fluentbit.io/manual/data-pipeline/outputs/chronicle), [`gcs`](https://docs.fluentbit.io/manual/data-pipeline/outputs/gcs) (5.x).
- **Through the plugin `http`:** [Dynatrace](https://docs.fluentbit.io/manual/data-pipeline/outputs/dynatrace), [Observe](https://docs.fluentbit.io/manual/data-pipeline/outputs/observe),
  [OpenObserve](https://docs.fluentbit.io/manual/data-pipeline/outputs/openobserve), [Bronto](https://docs.fluentbit.io/manual/data-pipeline/outputs/bronto).
- **Through the plugin `opentelemetry`:** [Dash0](https://docs.fluentbit.io/manual/data-pipeline/outputs/dash0), [Parseable](https://docs.fluentbit.io/manual/data-pipeline/outputs/parseable).
- **Queues and databases:** [`kafka-rest`](https://docs.fluentbit.io/manual/data-pipeline/outputs/kafka-rest-proxy), [`nats`](https://docs.fluentbit.io/manual/data-pipeline/outputs/nats),
  [`influxdb`](https://docs.fluentbit.io/manual/data-pipeline/outputs/influxdb), [`pgsql`](https://docs.fluentbit.io/manual/data-pipeline/outputs/postgresql) (5.x).
- **Other services:** [`gelf`](https://docs.fluentbit.io/manual/data-pipeline/outputs/gelf) (Graylog), [`logdna`](https://docs.fluentbit.io/manual/data-pipeline/outputs/logdna),
  [`slack`](https://docs.fluentbit.io/manual/data-pipeline/outputs/slack), [`skywalking`](https://docs.fluentbit.io/manual/data-pipeline/outputs/skywalking), [`td`](https://docs.fluentbit.io/manual/data-pipeline/outputs/treasure-data),
  [`oracle_log_analytics`](https://docs.fluentbit.io/manual/data-pipeline/outputs/oci-logging-analytics), [`arvancloud_cloudlogs`](https://docs.fluentbit.io/manual/data-pipeline/outputs/arvancloud_cloudlogs) (5.x).
- **Connections:** [`udp`](https://docs.fluentbit.io/manual/data-pipeline/outputs/udp), [`websocket`](https://docs.fluentbit.io/manual/data-pipeline/outputs/websocket),
  [`vivo_exporter`](https://docs.fluentbit.io/manual/data-pipeline/outputs/vivo-exporter).
