# Processors and routes: per source, and by content

The warnings were tested in Fluent Bit 4.2.2 and 5.2.1, except where it says "(docs)": that comes from the
documentation.

- [Which one](#which-one) · [Tags](#tags-the-normal-way) · [Processors](#processors) · [`content_modifier`](#content_modifier) ·
  [Conditions](#conditions) · [Routes](#routes)
- [Used less](#used-less) · [The rest (5.x)](#the-rest-5x)

**Processors and routes only exist in YAML and from Fluent Bit 4.2.** Use the output `yaml_config`; both classic outputs become
`null`. So you can't use them with FireLens and the AWS init image. Use filters and `rewrite_tag` there.

## Which one

| I want to | Use |
|---|---|
| Send everything from one source to one or more outputs | [Tags and `match`](#tags-the-normal-way) |
| Change the records of one source only, or for one destination only | A processor |
| Send records to another output because of what is in them | Routes; without YAML: [`rewrite_tag`](filters.md#rewrite_tag) |
| Drop records | [`grep`](filters.md#grep), as a filter or a processor |

## Tags: the normal way

[Documentation](https://docs.fluentbit.io/manual/data-pipeline/router)

Each input gives its records a `tag`. Every filter and output whose `match` fits that tag gets them. `*` fits
everything, also in the middle (`app.*.log`). `match_regex` takes a pattern, and wins from `match`.

- **If no output fits, the records are lost without a message.**
- If more outputs fit, each gets all records.

## Processors

[Documentation](https://docs.fluentbit.io/manual/data-pipeline/processors/filters)

`processors` of an input change its records before the filters. `processors` of an output change what
that output sends, and nothing else. They run in the order of the list, without `match`. The `name` is a
processor from this page, or a filter:

```hcl
inputs = [
  {
    name = "tail"
    tag  = "app.log"
    extra_properties = [
      { key = "path", value = "/var/log/app.log" },
    ]
    processors = [
      {
        name = "parser"
        extra_properties = [
          { key = "key_name", value = "log" },
          { key = "parser", value = "app_json" },
          { key = "reserve_data", value = "true" },
        ]
      },
      {
        name = "lua"
        extra_properties = [
          { key = "call", value = "shorten" },
          {
            key   = "code"
            value = <<-EOT
              function shorten(tag, time, record)
                if type(record["message"]) == "string" then
                  record["message"] = record["message"]:sub(1, 1000)
                end
                return 2, time, record
              end
            EOT
          },
        ]
      },
    ]
  },
]

parsers = [{ name = "app_json", format = "json" }]

outputs_ = [
  { name = "stdout" },
  {
    name = "http"
    extra_properties = [
      { key = "host", value = "partner.example.com" },
      { key = "port", value = "443" },
      { key = "tls", value = "on" },
    ]
    processors = [
      {
        name = "content_modifier"
        extra_properties = [
          { key = "action", value = "delete" },
          { key = "key", value = "patient_id" },
        ]
      },
    ]
  },
]
```

- Here `stdout` still prints `patient_id`; only `http` doesn't get it.
- The module makes processors for logs only. It can't make them for metrics or traces.
- `rewrite_tag` can't be a processor of an output in 5.2 (docs).
- Processors run in the thread of their input or output, and filters all in one. So heavy work is faster in a processor (docs).

## `content_modifier`

Changes one field at a time. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/processors/content-modifier)

```hcl
inputs = [
  {
    name = "dummy"
    tag  = "app.log"
    processors = [
      {
        name = "content_modifier"
        extra_properties = [
          { key = "action", value = "upsert" },
          { key = "key", value = "env" },
          { key = "value", value = "prd" },
        ]
      },
      {
        name = "content_modifier"
        extra_properties = [
          { key = "action", value = "hash" },
          { key = "key", value = "email" },
        ]
        condition = {
          rules = [{ field = "$email", op = "regex", value = "@" }]
        }
      },
    ]
  },
]
```

| `action` | What it does | Needs |
|---|---|---|
| `insert` | Adds a field, only when it doesn't exist. | `key`, `value` |
| `upsert` | Adds or replaces a field. | `key`, `value` |
| `rename` | Renames a field. **It replaces a field that already has the new name.** | `key`, `value` (the new name) |
| `delete` | Removes a field. | `key` |
| `hash` | Replaces the value by its SHA-256. | `key` |
| `extract` | Makes fields from the named groups in a pattern. | `key`, `pattern` |
| `convert` | Makes another type: `string`, `boolean`, `int`, `double`. | `key`, `converted_type` |

`context` says where: `body` (default) or `attributes`, and for OpenTelemetry `otel_resource_attributes`,
`otel_scope_attributes` and `otel_log_attributes`.

- **It only finds fields at the top.** `a.b` or `$a['b']` as `key` does nothing, without a message. Use the `nest` or
  `lua` filter for those.
- **`hash` doesn't make data anonymous.** Someone with a list of e-mail addresses can calculate the same
  values. Use `delete` when nobody needs it.

## Conditions

[Documentation](https://docs.fluentbit.io/manual/data-pipeline/processors/conditional-processing)

A processor with a `condition` only changes records for which it is true. A route uses the same form.

```hcl
inputs = [
  {
    name = "dummy"
    tag  = "app.log"
    processors = [
      {
        name = "content_modifier"
        extra_properties = [
          { key = "action", value = "upsert" },
          { key = "key", value = "alert" },
          { key = "value", value = "yes" },
        ]
        condition = {
          op = "and"
          rules = [
            { field = "$level", op = "in", values = ["error", "fatal"] },
            { field = "$http['status']", op = "regex", value = "^5\\d\\d$" },
          ]
        }
      },
    ]
  },
]
```

| Attribute | What it is |
|---|---|
| `op` of the condition | `and` (default) or `or` |
| `field` | With `$`: `$level`, or `$http['status']` for a field inside another one |
| `op` of a rule | `eq`, `neq`, `gt`, `gte`, `lt`, `lte`, `regex`, `not_regex` with `value`; `in`, `not_in` with `values` |

- **Only `content_modifier` takes a condition.** For a filter as a processor, the module refuses it, because
  4.2.2 ignores it and changes every record.
- **A record without the field satisfies `lt`, `lte`, `neq` and `not_regex`.** So a route for `$duration` with `lt` also takes every line
  that wasn't parsed. Add a rule that the field has to exist: `{ field = "$duration", op = "regex", value = "." }`.
- Text and numbers are the same here: `"500"` and `500` both match `eq` with `500`. (`grep` does need text.)
- `$${VAR}` isn't replaced in a rule. The module refuses it.

## Routes

`routes` of an input send each record to outputs, by their `alias`:

```hcl
inputs = [
  {
    name = "tail"
    tag  = "app.log"
    extra_properties = [
      { key = "path", value = "/var/log/app.log" },
      { key = "parser", value = "app_json" },
    ]
    routes = [
      {
        name    = "errors"
        outputs = ["alerts", "error-archive"]
        condition = {
          rules = [{ field = "$level", op = "in", values = ["error", "fatal"] }]
        }
      },
      { name = "debug", outputs = ["nowhere"], condition = { rules = [{ field = "$level", op = "eq", value = "debug" }] } },
      { name = "other", outputs = ["archive"], default = true },
    ]
  },
]

parsers = [{ name = "app_json", format = "json" }]

outputs_ = [
  {
    name  = "http"
    alias = "alerts"
    extra_properties = [
      { key = "host", value = "alerts.example.com" },
      { key = "port", value = "443" },
      { key = "tls", value = "on" },
    ]
  },
  {
    name  = "cloudwatch_logs"
    alias = "error-archive"
    extra_properties = [
      { key = "region", value = "eu-west-1" },
      { key = "log_group_name", value = "/acme/app" },
      { key = "log_stream_prefix", value = "errors-" },
    ]
  },
  {
    name  = "cloudwatch_logs"
    alias = "archive"
    extra_properties = [
      { key = "region", value = "eu-west-1" },
      { key = "log_group_name", value = "/acme/app" },
      { key = "log_stream_prefix", value = "app-" },
    ]
  },
  { name = "null", alias = "nowhere" },
]
```

What goes wrong:

- **Routes don't see what filters do.** They decide before the filters run. A field from the filter `parser` doesn't exist yet,
  so every record takes the default route. Parse in the input (`parser` of `tail`) or in `processors`.
- **To a filter, the tag of a routed record is the name of its route**, not the tag of the input. With `match = "app.log"`, a filter
  doesn't change the routed records, without a message, also when it has to remove sensitive data. Better: do it in `processors`
  of the input. Or use the name of the route as `match`, with one filter for each route. With `*`, a filter sees each record twice.
- **Records that a filter sends out again follow their tag, not the routes.** For `rewrite_tag`, use the name of the route as `match`,
  and give the output for the new tag a `match`. Give the outputs in the routes a `match` too, such as the tag of the input: their
  default `*` also fits the new records. Join lines in the input, because the [`multiline` filter](filters.md#multiline) can lose
  them here.
- **A pattern with a mistake in it never matches, without a message.** With `not_regex` it doesn't match
  either. Test each route with a record that has to take it.
- **A record takes every route whose condition is true.** It goes to several outputs then. The default route only gets
  what no other route took.
- **An output can only be in one route of an input.** The module refuses more, because Fluent Bit would lose
  records. Everything to one place and errors also to another? Use one output for each route: the example has two for the
  same log group.
- An input without routes still sends to every output whose `match` fits, also to those that a route uses.

The module also checks that:

- each processor and route has a name, which is unique among the routes of an input;
- each input with routes has one route with `default = true` and no condition. Use an output `null` to drop records;
- each name in `outputs` is the `alias` of one output, and isn't also the plugin name of another, or the name Fluent Bit gives it: `<plugin>.<index>`, such as `stdout.0`;
- an input with routes has an `alias` that no other input has. Only when no other input has the same plugin can it do without, as
  in the example. Otherwise 4.2.2 gives the routes to the first input with that plugin, such as the first of two `tail` inputs;
- no `alias` has a `$${VAR}` in it when an input has routes. Fluent Bit fills it in, but doesn't find the input or output
  by it. Use the text itself, or a Terraform variable;
- each output is in a route when every input has routes, or has a `match` of its own, for records from `rewrite_tag`;
- there are at least two outputs, or two inputs. With one of each, 4.2.2 ignores the routes.

## Used less

- **`sql`**: keeps certain fields or records: `query` is `SELECT level, message FROM STREAM WHERE level = 'error';`, with the
  `;`. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/processors/sql)
- **`opentelemetry_envelope`**: gives logs the form of OpenTelemetry, so that `content_modifier` can set
  `otel_resource_attributes` such as `service.name`. It has no settings. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/processors/opentelemetry-envelope)
- **`labels`**, **`metrics_selector`** and **`sampling`** work on metrics or traces. The module can't make
  those; write them in a file of your own. [labels](https://docs.fluentbit.io/manual/data-pipeline/processors/labels),
  [metrics_selector](https://docs.fluentbit.io/manual/data-pipeline/processors/metrics-selector), [sampling](https://docs.fluentbit.io/manual/data-pipeline/processors/sampling)

## The rest (5.x)

[`fts`](https://docs.fluentbit.io/manual/data-pipeline/processors/fluent-typed-scripting) (a script language with its own [examples](https://docs.fluentbit.io/manual/data-pipeline/processors/fluent-typed-scripting/recipes)),
[`journald_otel`](https://docs.fluentbit.io/manual/data-pipeline/processors/journald-otel), [`cumulative_to_delta`](https://docs.fluentbit.io/manual/data-pipeline/processors/cumulative-to-delta) and
[`tda`](https://docs.fluentbit.io/manual/data-pipeline/processors/tda), which both work on metrics.
