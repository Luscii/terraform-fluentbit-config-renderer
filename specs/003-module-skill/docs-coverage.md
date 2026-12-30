# Which Documentation the Skill Covers

Every page of the [Fluent Bit documentation](https://docs.fluentbit.io/manual)
at commit `b2b9317` (2026-12-28), with its level from FR-004. The names
are the pages' paths.

**How we chose:** we run containers on AWS, mostly ECS, and send logs to
Datadog and CloudWatch. What fits that is covered fully. Common
destinations elsewhere are brief. "5.x" means that the plugin isn't in
4.2.2.

## Inputs → `inputs.md`

| Level | Pages in `pipeline/inputs/` |
|---|---|
| Full | `tail` `forward` `http` `opentelemetry` `fluentbit-metrics` |
| Brief | `dummy` `syslog` `tcp` `udp` `systemd` `statsd` `prometheus-scrape-metrics` `standard-input` |
| Link | `kubernetes-events` `kafka` `elasticsearch` `splunk` `prometheus-remote-write` `prometheus-textfile` `node-exporter-metrics` `process-exporter-metrics` `cpu-metrics` `memory-metrics` `disk-io-metrics` `network-io-metrics` `docker-events` `docker-metrics` `podman-metrics` `nginx` `mqtt` `collectd` `blob` `exec` (not in the 5.2.2 image) `health` `fluentbit-logs` (5.x) |
| Out: Windows, hardware or test tools | `windows-event-log` `windows-event-log-winevtlog` `windows-exporter-metrics` `windows-system-statistics` `event-tracing-windows` `gpu-metrics` `thermal` `serial-interface` `kernel-logs` `ebpf` `exec-wasi` `head` `process` `random` |

## Parsers → `parsers.md`

| Level | Pages in `pipeline/parsers/` |
|---|---|
| Full | `configuring-parser` `json` `regular-expression` `multiline-parsing` `decoders` |
| Brief | `logfmt` `ltsv` `cri` |

## Filters → `filters.md`

| Level | Pages in `pipeline/filters/` |
|---|---|
| Full | `grep` `modify` `parser` `multiline-stacktrace` `nest` `record-modifier` `rewrite-tag` `lua` `throttle` |
| Brief | `ecs-metadata` `aws-metadata` `kubernetes` `type-converter` `log_to_metrics` `expect` `standard-output` |
| Link | `checklist` `geoip2-filter` `nightfall` `sysinfo` `wasm` |
| Out: not in the images that we test | `tensorflow` |

## Processors and routing → `processors-and-routes.md`

| Level | Pages in `pipeline/` |
|---|---|
| Full | `router` `processors/filters` `processors/content-modifier` `processors/conditional-processing` |
| Brief | `processors/labels` `processors/metrics-selector` `processors/sampling` `processors/sql` `processors/opentelemetry-envelope` |
| Link (5.x) | `processors/cumulative-to-delta` `processors/journald-otel` `processors/tda` `processors/fluent-typed-scripting` and the 11 pages below it |

## Outputs → `outputs.md`

| Level | Pages in `pipeline/outputs/` |
|---|---|
| Full | `cloudwatch` `s3` `firehose` `kinesis` `datadog` `opensearch` `http` `forward` `opentelemetry` `standard-output` `null` |
| Brief | `elasticsearch` `loki` `splunk` `kafka` `new-relic` `syslog` `tcp-and-tls` `file` `prometheus-exporter` `prometheus-remote-write` `output_formats` |
| Link | `azure` `azure_blob` `azure_kusto` `azure_logs_ingestion` `bigquery` `stackdriver` `stackdriver_special_fields` `chronicle` `gcs` (5.x) `postgresql` (5.x) `bronto` `dash0` `dynatrace` `gelf` `influxdb` `kafka-rest-proxy` `logdna` `nats` `observe` `oci-logging-analytics` `openobserve` `parseable` `skywalking` `slack` `treasure-data` `udp` `vivo-exporter` `websocket` `arvancloud_cloudlogs` (5.x) |
| Out: test tools | `counter` `exit` `flowcounter` `plot` |

## Delivery → `delivery.md`

| Level | Pages |
|---|---|
| Full | `pipeline/buffering` `administration/backpressure` `administration/scheduling-and-retries` `administration/networking` `administration/transport-security` `administration/dead-letter-queue` `administration/configuring-fluent-bit/yaml/service-section` |
| Brief | `administration/memory-management` `administration/multithreading` `administration/performance` `administration/http-proxy` |

## ECS → `ecs.md`

| Level | Pages |
|---|---|
| Full | `installation/downloads/aws-container` `administration/aws-credentials` `administration/configuring-fluent-bit/yaml/environment-variables-section` `administration/configuring-fluent-bit/classic-mode/variables` |
| Brief | `installation/downloads/docker` |
| Link | `installation/downloads/kubernetes` |

FireLens and the init image are in AWS's documentation, not in Fluent
Bit's. The skill takes them from there and from our ECS example.

## Troubleshooting → `troubleshooting.md`

| Level | Pages |
|---|---|
| Full | `administration/troubleshooting` `administration/monitoring` `administration/faq` `local-testing/logging-pipeline` `local-testing/validating-your-data-and-structure` |
| Brief | `administration/configuring-fluent-bit/command-line` `installation/upgrade-notes` |
| Link | `administration/hot-reload` `installation/whats-new-in-fluent-bit-v5` |

## The format itself → `SKILL.md`

| Level | Pages |
|---|---|
| Full | `administration/configuring-fluent-bit` `administration/configuring-fluent-bit/classic-mode/record-accessor` `administration/configuring-fluent-bit/yaml/pipeline-section` `administration/configuring-fluent-bit/yaml/parsers-section` `administration/configuring-fluent-bit/yaml/multiline-parsers-section` |
| Brief | `administration/configuring-fluent-bit/classic-mode` `administration/configuring-fluent-bit/classic-mode/configuration-file` `administration/configuring-fluent-bit/classic-mode/format-schema` `administration/configuring-fluent-bit/yaml` `concepts/data-pipeline` `concepts/key-concepts` |
| Link: **the module can't render these**, and the skill says so | `administration/configuring-fluent-bit/classic-mode/commands` `administration/configuring-fluent-bit/classic-mode/upstream-servers` `administration/configuring-fluent-bit/yaml/upstream-servers-section` `administration/configuring-fluent-bit/yaml/includes-section` `administration/configuring-fluent-bit/yaml/defaults-section` `administration/configuring-fluent-bit/yaml/plugins-section` `stream-processing/overview` `stream-processing/fluent-bit-sql` `stream-processing/check-keys-null-values` `stream-processing/tutorial` |

## Out

| Reason | Pages |
|---|---|
| Lists of the pages above | `pipeline/inputs` `pipeline/filters` `pipeline/outputs` `pipeline/parsers` `pipeline/processors` |
| General introduction | `concepts/glossary` `getting-started/quickstart` |
| Installing without a container | the other pages in `installation/` |
| Writing plugins or using the C library | all of `development/` |
