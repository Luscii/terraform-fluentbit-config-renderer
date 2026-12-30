# Troubleshooting

The warnings and messages were tested in Fluent Bit 4.2.2 and 5.2.1, except where it says "(docs)": that comes from the
documentation.

- [Try it with real lines](#try-it-with-real-lines) · [Nothing arrives](#nothing-arrives) · [Some lines are missing](#some-lines-are-missing) ·
  [The time is wrong](#the-time-is-wrong) · [A line isn't parsed](#a-line-isnt-parsed) · [It stops at the start](#it-stops-at-the-start)
- [Messages](#messages) · [Watch it](#watch-it) · [Command line and upgrades](#command-line-and-upgrades)

## Try it with real lines

This finds most mistakes, in a minute, without AWS. Use the version that will run on ECS: `amazon/aws-for-fluent-bit:3.6.0` contains
5.2.1, and `3.2.0` contains 4.2.2.

1. Copy the module's inputs to a test. Replace the input by a file, and the outputs by `stdout`, but keep
   **the same tag and `match`**. For FireLens, use a tag such as `app-firelens-test`, and put the text in `log`:

```hcl
inputs = [
  {
    name = "tail"
    tag  = "app-firelens-test"
    extra_properties = [
      { key = "path", value = "/test/input.log" },
      { key = "read_from_head", value = "true" },
    ]
  },
]

filters = [
  {
    name  = "parser"
    match = "app-firelens-*"
    extra_properties = [
      { key = "key_name", value = "log" },
      { key = "parser", value = "app_json" },
      { key = "reserve_data", value = "true" },
    ]
  },
]

parsers = [{ name = "app_json", format = "json" }]

outputs_ = [
  {
    name  = "stdout"
    match = "app-firelens-*"
    extra_properties = [
      { key = "format", value = "json_lines" },
    ]
  },
]
```

2. Write `yaml_config` to `test/fluent-bit.yaml`, and a few real lines to `test/input.log`. **Take one that has to arrive, one that has to be dropped, and one
   that isn't what you expect**, such as a line that isn't JSON. Remove personal data first.
3. Start it for five seconds:

```bash
docker run --rm -v "$PWD/test:/test:ro" --entrypoint timeout amazon/aws-for-fluent-bit:3.6.0 5 /fluent-bit/bin/fluent-bit -c /test/fluent-bit.yaml
```

4. Check that each line that has to arrive is there, that it has the right fields and time (`date`, in seconds), and that the log
   has no `[error]` or `[ warn]`.

For the classic files, use `-R /test/parsers.conf -c /test/fluent-bit.conf`.

Then check the names of all settings, because `stdout` doesn't check those of the real outputs. Write the list of a version to a file, and
search it for each plugin:

```bash
docker run --rm --entrypoint /fluent-bit/bin/fluent-bit amazon/aws-for-fluent-bit:3.6.0 -J > settings.json
```

**`--dry-run` isn't enough.** In 4.2.2, it accepts settings that don't exist. It does find mistakes in the format of the file.

More: [a pipeline on your own machine](https://docs.fluentbit.io/manual/local-testing/logging-pipeline), and
[checks with the `expect` filter](https://docs.fluentbit.io/manual/local-testing/validating-your-data-and-structure).

## Nothing arrives

Check in this order. After each step you know which half is wrong.

1. **Does Fluent Bit run?** Look at its own log. If it stopped: [It stops at the start](#it-stops-at-the-start).
2. **Does it read anything?** Add an output `stdout` with `match` as `*`.
   - No records: the input is the cause. For `tail`: does the path exist *in the container*? Are there new lines? It ignores what was already
     there, unless `read_from_head` is on.
   - Records do appear: go on.
3. **Does `match` fit?** Give `stdout` the same `match` as the real output. If the records disappear, the tag is different. On FireLens,
   it is `<container>-firelens-<task id>`. Use the `lua` filter to see it:

```hcl
filters = [
  {
    name = "lua"
    extra_properties = [
      { key = "call", value = "show" },
      { key = "code", value = "function show(tag, time, r) r['tag'] = tag return 2, time, r end" },
    ]
  },
]
```

4. **Does a filter drop them?** Leave out `grep`, `throttle` and `rewrite_tag` one by one. `grep` with `regex` drops every record without that
   field.
5. **Is the destination the cause?** Set `log_level` of the output to `debug`, and look for `failed to flush chunk`.
   - `AccessDenied` or 403: the task role, or the site of Datadog.
   - A timeout: security group, or no route to the internet. `no upstream connections available`: host, port or `tls`.
6. **Is it only late?** `s3` waits for `upload_timeout`: 10 minutes.

## Some lines are missing

| What you see | Cause | Check |
|---|---|---|
| A file stops halfway | A line over `buffer_max_size`: `lines are too long. Skipping file` | Set `skip_long_lines` and a larger `buffer_max_size` |
| Gaps when the destination was down | `retry_limit` is 1 by default: `cannot be retried` | [Retries](delivery.md#retries) |
| Gaps when it is busy | The input pauses: `paused (mem buf overlimit)` | [Memory](delivery.md#memory) |
| Only lines without a certain field | `grep` with `regex` | Use `exclude` |
| Never more than a certain number | `throttle` | `print_status` |
| Records with a new tag | No output fits the tag from `rewrite_tag` | `match` of the outputs |
| Records of an input with routes, after `multiline` or `rewrite_tag` | They follow their tag, not the routes | [Routes](processors-and-routes.md#routes) |
| Fields, not records | `parser` without `reserve_data` | Set it to `true` |
| The last lines before a stop | Not sent in time | [Stopping](delivery.md#stopping) |
| Lines from before the start | `tail` starts at the end | `read_from_head`, with `db` |
| A stack trace is there, but without its log line | A built-in multiline parser | [Your own rules](parsers.md#lines-that-belong-together) |
| Lines with a wrong time | They are there, at another time | [The time is wrong](#the-time-is-wrong) |

To find where they disappear, compare the [metrics](#watch-it) of input, filters and outputs.

## The time is wrong

| What you see | Cause |
|---|---|
| All times are the moment of reading | No `time_key`, or `time_format` doesn't fit: `invalid time format` in the log |
| Exactly one or two hours off | The time has no zone, and is read as UTC. Set `time_offset`, or log in UTC |
| No milliseconds | `time_format` has no `%L` |
| The time field is gone | Normal. `time_keep` keeps it |
| Firehose or Kinesis has no time | Set `time_key` in the output |
| CloudWatch shows them on another day | The same as the above; it sorts by the record's time |

Check: print with `stdout`, and compare `date` with the line. `date -u -r 1767323045` (macOS) or `date -u -d @1767323045` (Linux)
shows it as a time.

## A line isn't parsed

The record still has the whole line in `log`. Fluent Bit doesn't report this.

1. Is the parser named in `tail` or in a `parser` filter, and does the filter's `match` fit?
2. Is it defined? Look for `is not registered`.
3. Is the text in the field from `key_name`? On FireLens that is `log`.
4. JSON: is there text in front of it, such as a date? Is it spread over several lines? Test the line with `jq`.
5. A pattern: test it with a real line in an editor for **Ruby** patterns. Look at the pattern in `yaml_config` and not in Terraform,
   because `\\d` has to be `\d` there.
6. A line from `multiline` ends with a line break when it comes from `tail`, so `$` may not fit.
7. Different kinds of lines? Name several parsers in one `parser` filter.

## It stops at the start

The first `[error]` says why. The ones after it are a result.

| Message | Cause |
|---|---|
| `unknown configuration property 'x'` | A typo, or a setting from a newer version |
| `requested parser 'x' not found` | The filter names a parser that isn't defined, or the parsers file isn't loaded (`-R`) |
| `parser not set` | `syslog` needs a `parser` |
| `Both 'regex' and 'exclude' are set` | `grep` with `logical_op` |
| `'bucket' is a required parameter`, `no ApiKey configuration key defined` | A required setting is missing |
| Something about `storage.path` | `storage_type = "filesystem"` without `storage_path` in `service` |
| `parser 'json' not registered` with `[multiline]` | The built-in `json` for several lines is 5.x |

On ECS, also look at the reason why the task stopped. `level=fatal` with `Cannot download … from s3` means that the init image couldn't read a
file: check its name and the task role. [The exit code is 0 then](ecs.md#what-goes-wrong).

## Messages

| Message | What it means | Lost? |
|---|---|---|
| `failed to flush chunk … retry in 6 seconds` | Sending failed; it tries again | No |
| `chunk … cannot be retried` | The last try failed | **Yes** |
| `chunk will not be retried` or `Not retrying` | The destination refused it, for example because of the token. See [retries](delivery.md#retries) | **Yes** |
| `[filter:lua…] error code 2` | An error in the [Lua code](filters.md#lua) | In 5.x that record. In 4.2.2 the block goes on **unfiltered** |
| `paused (mem buf overlimit)` | Too much is waiting | Not yet, for `tail` |
| `requires a larger buffer size, lines are too long. Skipping file` | It no longer reads this file | **Yes** |
| `have long lines. Skipping long lines` | It skips those lines | Only those |
| `read error, check permissions: /var/log/app/*.log` | The directory doesn't exist in the container, or can't be read | Nothing is read |
| `invalid time format` | The record gets the current time | No |
| `'Match' may cause infinite loop` | `rewrite_tag` fits its own new tag | **Yes, in 4.2.2** |

## Watch it

[Documentation](https://docs.fluentbit.io/manual/administration/monitoring)

```hcl
service = {
  http_server = "on"
  http_port   = 2020
  extra_properties = [
    { key = "health_check", value = "on" },
  ]
}
```

| Address | What it gives |
|---|---|
| `/api/v1/uptime` | Whether it runs |
| `/api/v1/health` | `ok`, or an error after too many failures. Needs `health_check` |
| `/api/v2/metrics/prometheus` | All numbers |

| Metric | Alarm when |
|---|---|
| `fluentbit_output_dropped_records_total` | It rises: records are lost |
| `fluentbit_output_retries_failed_total` | It rises: the same, in blocks |
| `fluentbit_input_ingestion_paused` | It stays 1 |
| `fluentbit_input_records_total` | It stops rising, while the application does log |
| `fluentbit_filter_drop_records_total` | It rises faster than you expect |

Give inputs, filters and outputs an `alias`, or the metrics call them `http.0`. These numbers don't count for `s3`, which keeps its own
queue. The server has no password, so don't open its port to others.

## Command line and upgrades

- **[Command line](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/command-line):** `-c` configuration, `-R` parsers, `-J` all settings as JSON, `-D`
  dry run, `-V` version. What is in the file wins from a flag such as `-f`.
- **[Before an upgrade](https://docs.fluentbit.io/manual/installation/upgrade-notes):** read the notes, and compare the settings of both versions with `-J`. In 5.2, for example,
  `modify` refuses values with spaces and no quotes, and `rewrite_tag` can't be a processor of an output any more. Then
  [try it](#try-it-with-real-lines) with the new image. What is new: [5.x](https://docs.fluentbit.io/manual/installation/whats-new-in-fluent-bit-v5).
- **[Hot reload](https://docs.fluentbit.io/manual/administration/hot-reload):** reads a changed file without a restart. On ECS, start new tasks instead.
- More: [troubleshooting](https://docs.fluentbit.io/manual/administration/troubleshooting), [questions](https://docs.fluentbit.io/manual/administration/faq).
