---
name: luscii-config-renderer
description: Turns typed Terraform variables into a Fluent Bit configuration (service, inputs, parsers, multiline parsers, filters, processors, routes and outputs), as YAML and as classic files. Use it when a container, ECS task with FireLens or server needs its own Fluent Bit configuration, when logs must be parsed, filtered, enriched, split over destinations or sent to CloudWatch, S3, Firehose, OpenSearch, Datadog or another endpoint, when logs don't arrive, lines are missing or Fluent Bit doesn't start, or when reviewing such a configuration. It only makes text and creates no resources. Don't use it to send the logs of a Fargate service to Datadog, because the ecs-fargate-datadog-container-definitions module does that completely.
license: MIT
---

# Using the Fluent Bit config renderer

The module turns Terraform variables into the text of a Fluent Bit configuration. You
save that text and start Fluent Bit with it. `terraform plan` stops on many mistakes,
but the module doesn't know the settings of each plugin. **Fluent Bit rarely
complains about those: often it just loses records.** So check them as described
under [Before you finish](#before-you-finish).

**Something else fits better when** a Fargate service has to send its logs to Datadog
(use `luscii/ecs-fargate-datadog-container-definitions/aws`), or when the `awslogs` driver
is enough because nothing has to be parsed, dropped or split.

## Example

Read JSON lines from a file, use their own time, drop debug lines, send to CloudWatch:

```hcl
module "fluent_bit" {
  source  = "registry.connectstudios.com/luscii/config-renderer/fluentbit"
  version = "1.0.0"

  service = {
    flush = "1"
  }

  inputs = [
    {
      name = "tail"
      tag  = "app.log"
      extra_properties = [
        { key = "path", value = "/var/log/app/*.log" },
        { key = "parser", value = "app_json" },
      ]
    },
  ]

  parsers = [
    {
      name        = "app_json"
      format      = "json"
      time_key    = "time"
      time_format = "%Y-%m-%dT%H:%M:%S.%L%z"
    },
  ]

  filters = [
    {
      name  = "grep"
      match = "app.*"
      extra_properties = [
        { key = "exclude", value = "level ^debug$" },
      ]
    },
  ]

  outputs_ = [
    {
      name        = "cloudwatch_logs"
      match       = "app.*"
      retry_limit = "10"
      extra_properties = [
        { key = "region", value = "eu-west-1" },
        { key = "log_group_name", value = "/acme/orders" },
        { key = "log_stream_prefix", value = "app-" },
      ]
    },
  ]
}
```

Look up the newest version of the module in the registry. It needs Terraform 1.3.2 or later.

## Which output to use

| Output | Use it when | How |
|---|---|---|
| `yaml_config` | You start Fluent Bit yourself, or use `processors` or `routes` | One file, including the parsers: `fluent-bit -c fluent-bit.yaml` |
| `classic_config` with `classic_parsers_config` | ECS with FireLens and the AWS init image, which can't load YAML | Two files. Load the parsers with `-R parsers.conf` or `service.parsers_file`; the init image does that itself |

The classic outputs are `null` as soon as `processors` or `routes` are used, because classic
format has neither. The name of the file has to end in `.yaml` or `.yml` for YAML.

## Inputs

All are optional. A configuration needs at least one input and one output, except when FireLens
adds those.

| Input | What it describes | Attributes, next to `name` and `extra_properties` |
|---|---|---|
| `service` | Fluent Bit as a whole | `flush`, `grace`, `log_level` (`info`), `log_file`, `http_server`, `http_listen`, `http_port`, `parsers_file`, `storage_path` |
| `inputs` | Where records come from | `tag`, `alias`, `log_level`, `mem_buf_limit`, `storage_type`, `routable`, `threaded`, `processors`, `routes` |
| `parsers` | How text becomes fields | `format`, `regex`, `time_key`, `time_format`, `time_keep`, `time_offset`, `types` |
| `multiline_parsers` | Which lines belong together | `type`, `rules` (`state`, `regex`, `next_state`), `match_string`, `parser`, `key_content`, `flush_timeout` |
| `filters` | What happens to records with a certain tag | `match` (`*`), `match_regex`, `alias`, `log_level` |
| `outputs_` | Where records go (with an underscore) | `match` (`*`), `match_regex`, `alias`, `log_level`, `retry_limit`, `workers`, `processors` |

**Everything else goes in `extra_properties`**, an ordered list of `{ key, value }`:

- Use the names from Fluent Bit's documentation, such as `path` or `multiline.parser`. Upper and
  lower case are the same.
- Values are always text: `"5"`, `"true"`. The module refuses an empty one, also in the other
  attributes. Leave the setting out instead.
- A key may repeat, for example `exclude` in `grep`. Put equal keys next to each other.
- A setting with its own attribute can't be here too.
- Write `$${NAME}` for an environment variable that Fluent Bit reads when it starts, and `\\d` for
  `\d` in a pattern. A field inside another one is `$kubernetes['pod_name']`: see
  [record accessor](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/classic-mode/record-accessor).

**Secrets:** never put a password or key in a value. It would be readable in Terraform's state and in the
file. Write `$${DD_API_KEY}`, and give the container that variable from Secrets Manager.

## Mistakes

These go wrong in practice, worst first. All were tested in Fluent Bit 4.2.2 and 5.2.1.

**Records disappear, without a message:**

1. **A `match` that fits no tag.** `apps.*` doesn't match the tag `app.log`. The records are
   dropped. On ECS, a tag is `<container>-firelens-<task id>`.
2. **Attributes that don't exist.** Terraform drops them silently. A filter such as
   `{ name = "grep", exclude = "log debug" }` then does nothing. This also happens when you pass the
   lists of the `luscii-presets` module: that module's rules use other attributes (`exclude`,
   `add_fields`), which **all get lost**. Rewrite each rule with `extra_properties`:

```hcl wrong
filters = [{ name = "modify", match = "app-*", add_fields = { env = "prd" } }]
```

```hcl
filters = [{ name = "modify", match = "app-*", extra_properties = [{ key = "set", value = "env prd" }] }]
```

3. **A `parser` filter without `reserve_data`.** All other fields of the record are lost.
4. **`grep` with `regex`** drops records that don't have the field, and never matches a number.
5. **Long lines, retries, limits.** `tail` stops reading a file after a line over 32 KB, and an output drops
   records after one retry. See [inputs](references/inputs.md) and
   [delivery](references/delivery.md).

**Fluent Bit doesn't start:**

6. **A setting that the version doesn't have**, or a typo in `extra_properties`: `unknown configuration property`.
   The online documentation describes the newest version, but AWS for Fluent Bit 3.6.0 contains
   **5.2.1** and 3.2.0 contains **4.2.2**. Look up which image the task runs. For example, `throttle` on an output only exists in 5.x.

**Something else happens than you wrote:**

7. **A wrong value**, such as `format = jsonlines`. Fluent Bit logs one line and uses the default.
8. **A typo in the `extra_properties` of `service`.** 4.2.2 ignores it without a message.
9. **Filters in the wrong order.** They run in the order of the list. Parse before you use a field.

## Before you finish

Do this for every configuration that you write or change:

1. **Read the linked page** for each plugin or setting that the references don't explain. They
   cover the most used ones.
2. **Check the names in the version that will run.** `fluent-bit -J` prints every plugin with its
   settings and defaults (not those of `service`). A dry run doesn't replace this: on 4.2.2, it
   accepts settings that don't exist.

```bash
docker run --rm --entrypoint /fluent-bit/bin/fluent-bit amazon/aws-for-fluent-bit:3.6.0 -J > settings.json
```

3. **Start it with a few real lines** and look at the records and the log:
   [troubleshooting](references/troubleshooting.md#try-it-with-real-lines) shows how.

If you can't run these, say which settings you didn't check.

## Which reference answers what

| Question | File |
|---|---|
| How do I read files, receive logs, or collect metrics? | [inputs.md](references/inputs.md) |
| How does text become fields, with the right time? How do stack traces stay together? | [parsers.md](references/parsers.md) |
| How do I drop, change or enrich records? | [filters.md](references/filters.md) |
| How do I do that for one source, or send records somewhere based on their content? | [processors-and-routes.md](references/processors-and-routes.md) |
| How do I send to CloudWatch, S3, Firehose, Datadog, OpenSearch, HTTP and so on? | [outputs.md](references/outputs.md) |
| How do I lose nothing when the destination is down? Retries, buffers, TLS, `service` | [delivery.md](references/delivery.md) |
| How do I use this on ECS with FireLens? Permissions and secrets | [ecs.md](references/ecs.md) |
| Nothing arrives, lines are missing, the time is wrong, it doesn't start | [troubleshooting.md](references/troubleshooting.md) |

## The format itself

You rarely need this, because the module writes the format.

- [How records flow](https://docs.fluentbit.io/manual/concepts/data-pipeline) and [the terms](https://docs.fluentbit.io/manual/concepts/key-concepts): input, then
  filters, then outputs, connected by tags.
- [Configuration](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit) in [YAML](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/yaml):
  [pipeline](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/yaml/pipeline-section),
  [parsers](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/yaml/parsers-section),
  [multiline parsers](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/yaml/multiline-parsers-section).
- [Classic](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/classic-mode):
  [file](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/classic-mode/configuration-file) and
  [format](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/classic-mode/format-schema).

**The module can't make these parts.** Write them in a file of your own:
[`@INCLUDE` and `@SET`](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/classic-mode/commands),
[includes](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/yaml/includes-section),
[defaults](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/yaml/defaults-section) (5.x),
[plugins](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/yaml/plugins-section),
upstream servers in [classic](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/classic-mode/upstream-servers) and
[YAML](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/yaml/upstream-servers-section), and
[stream processing](https://docs.fluentbit.io/manual/stream-processing/overview) with its [SQL](https://docs.fluentbit.io/manual/stream-processing/fluent-bit-sql),
[checks for missing keys](https://docs.fluentbit.io/manual/stream-processing/check-keys-null-values) and
[tutorial](https://docs.fluentbit.io/manual/stream-processing/tutorial).
