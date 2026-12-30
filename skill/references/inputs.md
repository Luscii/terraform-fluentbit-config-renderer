# Inputs: where records come from

Defaults are those of Fluent Bit 4.2.2; "5.x" marks what differs in 5.2.1. The warnings were
tested in both, except where it says "(docs)": that comes from the documentation.

- [Every input](#every-input) · [`tail`](#tail): files · [`forward`](#forward): FireLens and other Fluent Bits
- [`http`](#http) · [`opentelemetry`](#opentelemetry) · [`fluentbit_metrics`](#fluentbit_metrics)
- [Used less](#used-less) · [The rest](#the-rest)

On ECS with FireLens you need no input: FireLens adds it. See [ecs.md](ecs.md).

## Every input

| Attribute | What it does |
|---|---|
| `tag` | Name that `match` in filters and outputs refers to. **Always set it.** `*` in the tag of `tail` becomes the path of the file, with dots. |
| `alias` | Name in Fluent Bit's own log and metrics. |
| `mem_buf_limit` | Most memory for records that wait. After that the input pauses: see [delivery.md](delivery.md). |
| `storage_type` | `filesystem` keeps waiting records on disk. Needs `storage_path` in `service`. |
| `threaded` | `true` gives the input its own thread, for a busy source. |
| `routable` | `false` keeps the records away from all outputs. |
| `log_level` | Log level for this input only. |
| `processors`, `routes` | YAML only: see [processors-and-routes.md](processors-and-routes.md). |

## `tail`

Reads files, line by line. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/inputs/tail)

```hcl
inputs = [
  {
    name          = "tail"
    tag           = "app.log"
    mem_buf_limit = "50M"
    extra_properties = [
      { key = "path", value = "/var/log/app/*.log" },
      { key = "exclude_path", value = "*.gz" },
      { key = "parser", value = "app_json" },
      { key = "db", value = "/var/fluent-bit/tail.db" },
      { key = "read_from_head", value = "true" },
      { key = "buffer_max_size", value = "1M" },
      { key = "skip_long_lines", value = "true" },
    ]
  },
]

parsers = [{ name = "app_json", format = "json" }]
```

| Setting | Default | What it does |
|---|---|---|
| `path` | none | Files, separated by commas. `*` is allowed. |
| `exclude_path` | none | Files to leave out, same form. |
| `parser` | none | Parser for each line. Without one, the line is text in `log`. |
| `multiline.parser` | none | Joins lines. Several, separated by commas: the first that fits wins. |
| `read_from_head` | `false` | `true` also reads what was in the file before Fluent Bit started. |
| `db` | none | File that remembers how far each file was read. Put it on a disk that survives a restart. |
| `key` | `log` | Field with the text of the line. |
| `path_key` | none | Field that gets the path of the file. |
| `offset_key` | none | Field that gets the position in the file. |
| `buffer_chunk_size` | `32k` | First size of the buffer for each file. |
| `buffer_max_size` | `32k` | Longest line that fits. |
| `skip_long_lines` | `false` | `true` skips a line that is too long and goes on. |
| `truncate_long_lines` | `false` | `true` cuts off such a line instead of skipping it. |
| `skip_empty_lines` | `false` | Leaves out empty lines. |
| `refresh_interval` | `60` | Seconds between looking for new files. |
| `rotate_wait` | `5` | Seconds to keep reading a file after it was rotated. |
| `ignore_older` | `0` | Ignores files that didn't change for this long, such as `1d`. |
| `inotify_watcher` | `true` | `false` checks the files at intervals. Use it on network disks that send no changes (docs). |

What goes wrong:

- **It stops reading a file at the first line over `buffer_max_size`** (32 KB), and logs one error. Everything after it in
  that file is lost. Set `skip_long_lines`, and make `buffer_max_size` larger than your longest line.
- **It only reads new lines.** What was already in the file is ignored, unless `read_from_head` is `true`.
  Without `db`, that setting sends everything again after each restart.
- **A line that isn't JSON doesn't fail.** With a JSON `parser`, it stays as text in `log`. So count on records with and
  without your fields.
- `multiline.parser` and `parser` don't go together. To parse the joined text, use the `parser` filter
  after it: see [parsers.md](parsers.md#lines-that-belong-together).

## `forward`

Receives records from FireLens, another Fluent Bit or Fluentd. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/inputs/forward)

It listens on port 24224 (`listen`, `port`). The sender sets the tags, so `match` has to fit those.

```hcl
inputs = [
  {
    name = "forward"
    extra_properties = [
      { key = "listen", value = "0.0.0.0" },
      { key = "port", value = "24224" },
      { key = "shared_key", value = "$${FORWARD_KEY}" },
      { key = "self_hostname", value = "collector" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `unix_path` | none | Listens on a socket file instead of a port. |
| `tag_prefix` | none | Text in front of the tag of the sender. |
| `shared_key` | none | Password that the sender must also have. |
| `security.users` | none | User name and password, with a space in between. |
| `buffer_max_size` | `6144000` | Largest message. A larger one is refused. |

- **The attribute `tag` replaces the tag of the sender** (docs). Leave it out to keep the tags.
- Without `shared_key`, everyone who can reach the port can send records. `shared_key` alone doesn't encrypt:
  add `tls` with a certificate.

## `http`

Receives JSON over HTTP. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/inputs/http)

It listens on port 9880. The path of the request becomes the tag: `/app.log` gives `app.log`. The attribute `tag` only counts
for requests without a path.

```hcl
inputs = [
  {
    name = "http"
    extra_properties = [
      { key = "listen", value = "0.0.0.0" },
      { key = "port", value = "9880" },
      { key = "successful_response_code", value = "204" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `tag_key` | none | Field whose value becomes the tag. |
| `successful_response_code` | `201` | `200`, `201` or `204`. |
| `success_header` | none | Extra header in the answer: `X-Name value`. |
| `buffer_max_size` | `4M` | Largest request. A larger one is refused. |

- **It has no password.** In 4.2.2, only the network and `tls` protect it. The `oauth2.*` settings are 5.x.
- While the input is paused, it closes connections without an answer (docs). The sender has to try again.

## `opentelemetry`

Receives logs, metrics and traces over OTLP, both HTTP and gRPC. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/inputs/opentelemetry)

It listens on port 4318, also for gRPC.

```hcl
inputs = [
  {
    name = "opentelemetry"
    tag  = "otel"
    extra_properties = [
      { key = "listen", value = "0.0.0.0" },
      { key = "port", value = "4318" },
      { key = "tag_from_uri", value = "false" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `tag_from_uri` | `true` | Makes the tag from the path: `v1_logs`, `v1_metrics` or `v1_traces`. |
| `logs_body_key` | none | Field that gets the text of a log. |
| `logs_metadata_key` | `otlp` | Name for the OpenTelemetry fields in the metadata. |
| `raw_traces` | `false` | Sends traces on as they are, as a log. |
| `successful_response_code` | `201` | Answer when it worked. |

- **In 4.2.2, your `tag` is ignored**, so a `match` on it fits nothing, unless `tag_from_uri` is `false`. In 5.2.1, your `tag`
  wins. Set both to get the same in each version.
- Filters only work on logs. Use a processor to change metrics or traces.

## `fluentbit_metrics`

Fluent Bit's own numbers: records received, sent, retried and dropped. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/inputs/fluentbit-metrics)

```hcl
inputs = [
  {
    name = "fluentbit_metrics"
    tag  = "metrics.fluentbit"
    extra_properties = [
      { key = "scrape_interval", value = "30" },
    ]
  },
]

outputs_ = [
  {
    name  = "prometheus_exporter"
    match = "metrics.*"
    extra_properties = [
      { key = "port", value = "2021" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `scrape_interval` | `2` | Seconds between two measurements. |
| `scrape_on_start` | `false` | Also measures right after the start. |

- **These are metrics, not logs.** Only outputs that take metrics can send them, such as `prometheus_exporter`,
  `prometheus_remote_write`, `opentelemetry` and `cloudwatch_logs`. Keep them away from the others with `match`.
- Which numbers to watch: see [troubleshooting.md](troubleshooting.md#watch-it).

## Used less

- **`dummy`**: makes test records. `dummy` is the record as JSON, `rate` the number per second (1), `samples`
  when to stop (0: never). [Documentation](https://docs.fluentbit.io/manual/data-pipeline/inputs/dummy)
- **`syslog`**: receives syslog. Needs `parser` (such as `syslog-rfc5424`, which you define yourself) and `mode`:
  `unix_udp` (default), `unix_tcp`, `tcp` or `udp`. The first two need `path`; the others use port 5140. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/inputs/syslog)
- **`tcp`** and **`udp`**: receive JSON on port 5170. For text, set `format` to `none` and give a `separator`, such as `\n`.
  The setting `parser` is 5.x. [tcp](https://docs.fluentbit.io/manual/data-pipeline/inputs/tcp), [udp](https://docs.fluentbit.io/manual/data-pipeline/inputs/udp)
- **`systemd`**: reads the journal. `systemd_filter` takes `_SYSTEMD_UNIT=docker.service` and may repeat; `db` remembers the
  position. The container needs the journal's directory mounted. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/inputs/systemd)
- **`statsd`**: receives StatsD metrics on port 8125. In 4.2.2, they become logs, unless `metrics` is on.
  [Documentation](https://docs.fluentbit.io/manual/data-pipeline/inputs/statsd)
- **`prometheus_scrape`**: fetches metrics from `host` and `port`, every `scrape_interval` (10s), from `metrics_path`
  (`/metrics`). [Documentation](https://docs.fluentbit.io/manual/data-pipeline/inputs/prometheus-scrape-metrics)
- **`stdin`**: reads what is piped into Fluent Bit. It stops when the input ends, so it is for tests only. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/inputs/standard-input)

## The rest

Read the page before you use one of these.

- **Other systems:** [`kubernetes_events`](https://docs.fluentbit.io/manual/data-pipeline/inputs/kubernetes-events),
  [`kafka`](https://docs.fluentbit.io/manual/data-pipeline/inputs/kafka), [`mqtt`](https://docs.fluentbit.io/manual/data-pipeline/inputs/mqtt),
  [`elasticsearch`](https://docs.fluentbit.io/manual/data-pipeline/inputs/elasticsearch) (receives what is meant for Elasticsearch),
  [`splunk`](https://docs.fluentbit.io/manual/data-pipeline/inputs/splunk), [`collectd`](https://docs.fluentbit.io/manual/data-pipeline/inputs/collectd),
  [`prometheus_remote_write`](https://docs.fluentbit.io/manual/data-pipeline/inputs/prometheus-remote-write).
- **The machine:** [`node_exporter_metrics`](https://docs.fluentbit.io/manual/data-pipeline/inputs/node-exporter-metrics),
  [`process_exporter_metrics`](https://docs.fluentbit.io/manual/data-pipeline/inputs/process-exporter-metrics), [`cpu`](https://docs.fluentbit.io/manual/data-pipeline/inputs/cpu-metrics),
  [`mem`](https://docs.fluentbit.io/manual/data-pipeline/inputs/memory-metrics), [`disk`](https://docs.fluentbit.io/manual/data-pipeline/inputs/disk-io-metrics),
  [`netif`](https://docs.fluentbit.io/manual/data-pipeline/inputs/network-io-metrics), [`health`](https://docs.fluentbit.io/manual/data-pipeline/inputs/health) (is a port open?).
- **Containers and services:** [`docker_events`](https://docs.fluentbit.io/manual/data-pipeline/inputs/docker-events),
  [`docker`](https://docs.fluentbit.io/manual/data-pipeline/inputs/docker-metrics) (metrics), [`podman_metrics`](https://docs.fluentbit.io/manual/data-pipeline/inputs/podman-metrics),
  [`nginx_metrics`](https://docs.fluentbit.io/manual/data-pipeline/inputs/nginx).
- **Files and commands:** [`prometheus_textfile`](https://docs.fluentbit.io/manual/data-pipeline/inputs/prometheus-textfile),
  [`blob`](https://docs.fluentbit.io/manual/data-pipeline/inputs/blob) (large files), [`exec`](https://docs.fluentbit.io/manual/data-pipeline/inputs/exec) (output of a command; not in the
  `fluent/fluent-bit` image).
- **5.x:** [`fluentbit_logs`](https://docs.fluentbit.io/manual/data-pipeline/inputs/fluentbit-logs), Fluent Bit's own log as records.
