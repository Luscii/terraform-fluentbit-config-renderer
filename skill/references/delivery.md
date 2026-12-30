# Delivery: lose as little as possible

The warnings were tested in Fluent Bit 4.2.2 and 5.2.2, except where it says "(docs)": that comes from the
documentation.

- [What happens by default](#what-happens-by-default) · [Retries](#retries) · [Memory](#memory) · [Disk](#disk) · [Rejected records](#rejected-records)
- [Stopping](#stopping) · [TLS and network](#tls-and-network) · [`service`](#service) · [Speed](#speed)

## What happens by default

Fluent Bit collects records in blocks of about 2 MB, in memory, and sends them every second. If sending fails, it tries **once more** and
then **drops the block**. If Fluent Bit stops hard, everything in memory is gone. That is too little for most logs. A
good start:

```hcl
service = {
  flush        = "1"
  grace        = 30
  storage_path = "/var/fluent-bit/storage"
  extra_properties = [
    { key = "storage.max_chunks_up", value = "64" },
  ]
}

inputs = [
  {
    name          = "tail"
    tag           = "app.log"
    storage_type  = "filesystem"
    mem_buf_limit = "50M"
    extra_properties = [
      { key = "path", value = "/var/log/app.log" },
      { key = "db", value = "/var/fluent-bit/tail.db" },
      { key = "read_from_head", value = "true" },
    ]
  },
]

outputs_ = [
  {
    name        = "http"
    match       = "app.*"
    retry_limit = "10"
    extra_properties = [
      { key = "host", value = "logs.example.com" },
      { key = "port", value = "443" },
      { key = "tls", value = "on" },
      { key = "storage.total_limit_size", value = "1G" },
    ]
  },
]
```

**Set `db` and `read_from_head` together.** The first start then also reads the lines that were already in the file, and a
restart goes on where it stopped. Without `read_from_head`, the first start skips those lines. Without `db`, every
restart sends them again.

## Retries

[Documentation](https://docs.fluentbit.io/manual/administration/scheduling-and-retries)

`retry_limit` of an output is how often to try **again**: a number, `no_limits` or `no_retries`.

- **The default is 1.** An outage of half a minute then already costs records. The log says `cannot be retried`.
- **The value for "keep trying" is `no_limits`.** The module refuses values that Fluent Bit doesn't know, such as `0` or `never`.
- **The module can't check a variable.** If `$${RETRY_LIMIT}` is empty or wrong, Fluent Bit logs at most a warning and uses the default of 1.
- With `no_limits`, the queue grows for as long as sending fails. Limit it with
  `storage.total_limit_size`, or one bad block can stay forever.
- **Some outputs don't try again when the destination refuses a block, whatever `retry_limit` says.** Then an expired token
  loses every record. The log says `will not be retried`, `Not retrying` or only the status. Keep those blocks with
  [`storage.keep.rejected`](#rejected-records).

| Output | Drops the block at once on |
|---|---|
| `http`, `splunk` | 4xx, such as 401 and 403, but not 408 and 429 |
| `opentelemetry` | The same, and 500 |
| `loki` | 400 |
| `datadog`, `es`, `opensearch` | Nothing: they try again, also on 401 and 403 |

The wait before each try is random: at least `scheduler.base` (5 seconds), and at most twice that, then four times, eight
times and so on, up to `scheduler.cap` (2000 seconds) (docs). Calculated from that, on average:

| `retry_limit` | Survives an outage of about |
|---|---|
| `1` (default) | 8 seconds |
| `5` | 3 minutes |
| `8` | 20 minutes |
| `10` | an hour |

Both are in `extra_properties` of `service`. A lower `scheduler.cap` tries more often, but then survives a shorter outage. The `s3` output has its own retries.

## Memory

[Backpressure](https://docs.fluentbit.io/manual/administration/backpressure), [memory](https://docs.fluentbit.io/manual/administration/memory-management)

If a destination is slow, records pile up. `mem_buf_limit` of an input is the most it keeps in memory.

- **At that limit, the input pauses**, and logs `paused (mem buf overlimit)`. `tail` reads on from the same place later, unless the
  file was removed in the meantime. `forward`, `http`, `tcp` and `syslog` can't: the sender has to wait, or drops records.
- **Without `mem_buf_limit` there is no limit.** Fluent Bit then grows until the container is killed, and everything in memory
  is lost.
- An output can need twice as much on top, for its own copy. So count on about 3.6 × the sum of all `mem_buf_limit`s
  for the container (docs): 50 MB asks for 180 MB.
- With `storage_type = "memrb"`, the input doesn't pause but drops the oldest records.

## Disk

[Documentation](https://docs.fluentbit.io/manual/data-pipeline/buffering)

With `storage_type = "filesystem"`, records also go to disk. They survive a restart, and the memory
stays small.

- **It needs `storage_path` in `service`.** Without that, Fluent Bit doesn't start.
- `storage.max_chunks_up` (128) in `service` is how many blocks are in memory at once, for all inputs together. **This is the limit
  for memory now**: 128 × 2 MB = 256 MB. `mem_buf_limit` no longer pauses the input (docs).
- `storage.total_limit_size` of an **output** is how much may wait for it on disk. Above that, **the oldest blocks are dropped**.
  Without it, the disk fills up.
- `storage.pause_on_chunks_overlimit` of an input: `on` pauses it instead of writing more to disk.
- `storage.sync` as `full` is safer when the machine crashes, and slower. `storage.checksum` finds damaged blocks.
- `storage.backlog.mem_limit` limits the memory for what a previous run left behind.
- **The disk has to survive.** On Fargate it goes away with the task, so this only helps against a full memory and a
  slow destination, not against a task that stops.

## Rejected records

[Documentation](https://docs.fluentbit.io/manual/administration/dead-letter-queue)

Keep the blocks that couldn't be delivered, instead of dropping them:

```hcl
service = {
  storage_path = "/var/fluent-bit/storage"
  extra_properties = [
    { key = "storage.keep.rejected", value = "on" },
  ]
}
```

They are in `rejected/` under `storage_path`, one file per block, in Fluent Bit's own format. The name contains the tag, the status code
and the output. Nothing removes them (docs), so they can fill the disk:

- **4.2.2 has no limit.** It ignores `storage.rejected.limit` without a message. Set an alarm on the free space, and delete old files in
  `rejected/` yourself, for example with a scheduled task.
- In 5.x, `storage.rejected.limit`, such as `500M`, stops that. Above it, new rejected blocks aren't kept, with a warning.

## Stopping

When it gets the signal to stop, Fluent Bit stops reading and has `grace` seconds (5) to send the rest.

- **Set `grace` higher when retries or uploads take longer**, and lower than the time after which the platform kills it. On ECS that is
  `stopTimeout`: 30 seconds by default, at most 120 on Fargate.

## TLS and network

[TLS](https://docs.fluentbit.io/manual/administration/transport-security), [network](https://docs.fluentbit.io/manual/administration/networking), [proxy](https://docs.fluentbit.io/manual/administration/http-proxy)

These go in `extra_properties` of an output, and `tls…` also in that of an input that listens.

| Output setting | Default | What it does |
|---|---|---|
| `tls` | `off` | Encrypts. Doesn't change the port. |
| `tls.verify` | `on` | Checks the certificate of the server. |
| `tls.verify_hostname` | `off` | **Also checks that it is for this host.** Turn it on, so that no other valid certificate is accepted. |
| `tls.ca_file` | none | Your own certificate authority. |
| `tls.crt_file`, `tls.key_file` | none | Certificate and key. Required for an input that listens; for an output, when the server asks for one. |
| `tls.vhost` | none | Host name to ask for, when it differs from `host`. |
| `tls.min_version` | none | Such as `TLSv1.2`. |
| `net.connect_timeout` | `10s` | Longest time to connect, including TLS. |
| `net.io_timeout` | `0s` | Longest time without data. 0 is forever. |
| `net.keepalive` | `true` | Uses a connection again. |
| `net.keepalive_idle_timeout` | `30s` | Closes a connection after this much rest. Keep it lower than that of the load balancer. |
| `net.keepalive_max_recycle` | `2000` | New connection after this many uses. A lower number spreads better over several servers. |
| `net.dns.mode` | none | `TCP` when answers over UDP get lost. |

- **Never turn `tls.verify` off** to solve an error about certificates. Use `tls.ca_file`.
- For a proxy, set the environment variable `HTTP_PROXY`, also for HTTPS. `HTTPS_PROXY` doesn't exist here. List what
  goes direct in `NO_PROXY`, and don't forget `169.254.170.2` for the credentials of ECS (docs).

## `service`

[Documentation](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/yaml/service-section)

| Attribute | Default | What it does |
|---|---|---|
| `flush` | `1` | Seconds between sending. A higher number makes fewer, larger requests. |
| `grace` | `5` | Seconds to finish when stopping. |
| `log_level` | `info` | `off`, `error`, `warn`, `info`, `debug` or `trace`. |
| `log_file` | none | Fluent Bit's own log, to a file. In a container, leave it out. |
| `http_server` | `off` | Starts a server for [metrics and health](troubleshooting.md#watch-it). |
| `http_listen`, `http_port` | `0.0.0.0`, `2020` | Where that listens. It has no password. |
| `parsers_file` | none | File with parsers, for classic format. |
| `storage_path` | none | Directory for [disk](#disk). |

In `extra_properties`:

| Service setting | Default | What it does |
|---|---|---|
| `scheduler.base`, `scheduler.cap` | `5`, `2000` | See [retries](#retries). |
| `storage.max_chunks_up` | `128` | See [disk](#disk). |
| `storage.metrics` | `on` | Adds how many blocks wait in memory and on disk to the server, at `/api/v1/storage`. |
| `health_check` | `off` | Turns on `/api/v1/health`. |
| `hc_errors_count`, `hc_retry_failure_count` | `5`, `5` | Not healthy above this many errors, or dropped blocks … |
| `hc_period` | `60` | … in this many seconds. |
| `hot_reload` | `off` | Reads the configuration again without a restart. |
| `json.escape_unicode` | `true` | `false` writes `é` instead of `\u00e9`. |

**A name that doesn't exist is ignored here**: without a message in 4.2.2, with a warning in 5.2.2. `fluent-bit -J`
doesn't list these either, so compare them with the page.

## Speed

[Threads](https://docs.fluentbit.io/manual/administration/multithreading), [performance](https://docs.fluentbit.io/manual/administration/performance)

First find out what is slow: often it is the destination. After that:

1. `workers` of an output: 2 to 4, for a slow destination. Records can then arrive in another order.
2. `threaded = true` for an input that has a lot to do.
3. A larger `buffer_chunk_size` and `buffer_max_size` for `tail`, such as `256k`.
4. Replace `lua` by other filters, or move it to [processors](processors-and-routes.md#processors), because all filters share one thread.
