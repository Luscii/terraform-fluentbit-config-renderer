# Filters: drop, change and enrich records

Defaults are those of Fluent Bit 4.2.2; "5.x" marks what differs in 5.2.1. The warnings were
tested in both, except where it says "(docs)": that comes from the documentation.

- [Which filter](#which-filter) · [Every filter](#every-filter)
- [`grep`](#grep) · [`modify`](#modify) · [`parser`](#parser) · [`multiline`](#multiline) · [`nest`](#nest) ·
  [`record_modifier`](#record_modifier) · [`rewrite_tag`](#rewrite_tag) · [`lua`](#lua) · [`throttle`](#throttle)
- [Used less](#used-less) · [The rest](#the-rest)

## Which filter

| I want to | Use |
|---|---|
| Drop or keep records | `grep` |
| Add, rename or remove fields | `modify`; `record_modifier` to keep only certain fields |
| Turn text in a field into fields | `parser` |
| Join the lines of a stack trace that arrive one by one | `multiline` |
| Move fields into or out of another field | `nest` |
| Give some records another tag, for another output | `rewrite_tag`, or [routes](processors-and-routes.md) in YAML |
| Limit the number of records | `throttle` |
| Hide a part of a text, calculate, anything else | `lua` |

## Every filter

- Filters run **in the order of the list**, on every record whose tag fits `match` (default `*`). Parse first, then drop,
  then change.
- `match_regex` wins from `match` when both are set.
- `alias` names the filter in Fluent Bit's metrics, and `log_level` sets its log level.
- To do this for one input or output only, use the filter as a [processor](processors-and-routes.md).

## `grep`

Keeps or drops records. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/grep)

```hcl
filters = [
  {
    name  = "grep"
    match = "app.*"
    extra_properties = [
      { key = "exclude", value = "path ^/health" },
      { key = "exclude", value = "$kubernetes['labels']['app'] ^test-" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `regex` | none | `field pattern`: keeps only records that match. |
| `exclude` | none | `field pattern`: drops records that match. |
| `logical_op` | `legacy` | `and` or `or`, for several of the same. By default all `regex` have to match, and one `exclude` is enough. |

- **`regex` drops records that don't have the field**, for example every line that wasn't parsed. `exclude` keeps those. So
  prefer `exclude`.
- **With `logical_op`, `regex` and `exclude` can't be in one filter**: Fluent Bit doesn't start. Use two filters.
- A pattern without `^` and `$` also matches in the middle: `level info` matches `information`.
- **It never matches a number.** After JSON, `status` is `200` and not `"200"`: `exclude` then keeps everything, and
  `regex` drops everything. Make text of it first:

```hcl
filters = [
  { name = "type_converter", extra_properties = [{ key = "int_key", value = "status status_text string" }] },
  { name = "grep", extra_properties = [{ key = "exclude", value = "status_text ^2" }] },
  { name = "modify", extra_properties = [{ key = "remove", value = "status_text" }] },
]
```

## `modify`

Adds, renames and removes fields, in the order of the list. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/modify)

```hcl
filters = [
  {
    name  = "modify"
    match = "app.*"
    extra_properties = [
      { key = "rename", value = "msg message" },
      { key = "set", value = "env prd" },
      { key = "set", value = "team \"Team Orders\"" },
      { key = "remove", value = "password" },
      { key = "remove_wildcard", value = "debug_" },
    ]
  },
]
```

| Setting | What it does |
|---|---|
| `set` | `field value`: writes the field, also when it exists. |
| `add` | `field value`: only when the field doesn't exist. |
| `rename`, `copy` | `from to`: only when `to` doesn't exist. |
| `hard_rename`, `hard_copy` | `from to`: also when `to` exists. |
| `remove` | Removes one field. |
| `remove_wildcard`, `remove_regex` | Removes every field that starts with this, or that matches this pattern. |
| `condition` | Only does the rest when this is true: `Key_value_equals level error`. May repeat; all have to be true. |

- **`rename` does nothing when the new name already exists**, and both fields stay. Use `hard_rename`.
- **`add` doesn't change an existing field.** Use `set`.
- **Put a value with spaces between quotes**: `\"Team Orders\"`. Without them, 4.2.2 ignores the setting without a message,
  and 5.2.1 doesn't start.
- It only changes fields at the top. For a field inside another one, use `nest` first, or `lua`.
- Conditions: `Key_exists`, `Key_does_not_exist`, `Key_value_equals`, `Key_value_does_not_equal`, `Key_value_matches`,
  `Key_value_does_not_match` and more: see the page.

## `parser`

Turns the text in a field into fields. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/parser)

```hcl
filters = [
  {
    name  = "parser"
    match = "app-firelens-*"
    extra_properties = [
      { key = "key_name", value = "log" },
      { key = "parser", value = "app_json" },
      { key = "parser", value = "app_text" },
      { key = "reserve_data", value = "true" },
    ]
  },
]

parsers = [
  { name = "app_json", format = "json" },
  { name = "app_text", format = "regex", regex = "^(?<level>\\w+): (?<message>.*)$" },
]
```

| Setting | Default | What it does |
|---|---|---|
| `key_name` | none | Field with the text. |
| `parser` | none | Name from `parsers`. May repeat: the first that fits is used. |
| `reserve_data` | `false` | Keeps the other fields of the record. |
| `preserve_key` | `false` | Also keeps the field with the text. |

- **Without `reserve_data`, all other fields are lost**, such as `container_name` from FireLens. Set it to `true` nearly
  always.
- **A parser that isn't defined stops Fluent Bit** at the start. Define each one in `parsers`.
- If no parser fits, the record stays as it was, without an error.

## `multiline`

Joins records that belong together, for sources that deliver line by line, such as FireLens. For files, do it in
`tail`. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/multiline-stacktrace)

```hcl
filters = [
  {
    name  = "multiline"
    match = "app-firelens-*"
    extra_properties = [
      { key = "multiline.key_content", value = "log" },
      { key = "multiline.parser", value = "java,python" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `multiline.parser` | none | Built-in names or names from `multiline_parsers`, separated by commas. |
| `multiline.key_content` | none | Field with the text. |
| `mode` | `parser` | `partial_message` joins lines that Docker split at 16 KB. |
| `flush_ms` | `2000` | Milliseconds to wait for the next line. |
| `buffer` | `true` | Also joins lines that arrive in different batches. Keep it on. |
| `emitter_mem_buf_limit` | `10M` | Memory for lines that wait. |

- **Make it the first filter.** The joined record starts again at the first filter, so filters before it run twice (docs).
- **Use only one for the same tag.** Two of them pass records to each other forever (docs). Name several parsers in one
  filter instead.
- **`java` and `python` start at the exception, so the log line before it stays a separate record.** To keep them together, use
  the rules in [parsers.md](parsers.md#lines-that-belong-together). `java` also only knows names such as `…Exception` or `…Error`.
- **Don't use it for an input with [routes](processors-and-routes.md#routes).** The joined record gets the name of the route as its tag. If no
  output matches that, the lines are lost, without a message. Join in the input.
- Docker only splits lines over 16 KB, so `parser` is usually the mode you need.

## `nest`

Moves fields into another field (`nest`) or out of it (`lift`). [Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/nest)

`{"http":{"status":200}}` becomes `{"http_status":200}`:

```hcl
filters = [
  {
    name  = "nest"
    match = "app.*"
    extra_properties = [
      { key = "operation", value = "lift" },
      { key = "nested_under", value = "http" },
      { key = "add_prefix", value = "http_" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `operation` | none | `nest` or `lift`. Required. |
| `nested_under` | none | For `lift`: the field to empty. |
| `wildcard` | none | For `nest`: which fields to move, such as `http_*`. May repeat. |
| `nest_under` | none | For `nest`: the field to put them in. |
| `add_prefix`, `remove_prefix` | none | Changes the names while moving. |

- `nest_under` and `nested_under` look alike. The first belongs to `nest`, the second to `lift`.
- It goes one level deep. Use the filter twice for two levels.

## `record_modifier`

Keeps only certain fields, or adds fields to every record. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/record-modifier)

```hcl
filters = [
  {
    name  = "record_modifier"
    match = "app.*"
    extra_properties = [
      { key = "allowlist_key", value = "level" },
      { key = "allowlist_key", value = "message" },
      { key = "record", value = "host $${HOSTNAME}" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `record` | none | `field value` to add. |
| `allowlist_key` | none | Field to keep; all others go. |
| `remove_key` | none | Field to remove. Not together with `allowlist_key`. |
| `uuid_key` | none | Field that gets a unique id. |

- **A record without any field left is dropped** (docs). That happens when none of the names in `allowlist_key` occur.

## `rewrite_tag`

Gives records with a certain value another tag, so that another output takes them.
[Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/rewrite-tag)

```hcl
inputs = [{ name = "dummy", tag = "app.log" }]

filters = [
  {
    name  = "rewrite_tag"
    match = "app.log"
    extra_properties = [
      { key = "rule", value = "$level ^error$ alerts.app true" },
    ]
  },
]

outputs_ = [
  { name = "null", match = "app.log" },
  { name = "stdout", match = "alerts.*" },
]
```

`rule` is `$field pattern new_tag keep`. With `true` at the end, the original also stays; with `false`, only the new one is
left. The new tag can use `$0`, `$1` (groups in the pattern), `$TAG` and `$field`.

| Setting | Default | What it does |
|---|---|---|
| `rule` | none | See above. May repeat: the first that fits is used. |
| `emitter_name` | none | Name in the metrics. |
| `emitter_storage.type` | `memory` | `filesystem` when the destination can be slow. |
| `emitter_mem_buf_limit` | `10M` | Memory for the new records. |

- **There has to be an output whose `match` fits the new tag.** Otherwise those records are lost, without a message.
- **When the input has [routes](processors-and-routes.md#routes), `match` has to be the name of a route**, not the tag of the input.
- **The new tag must not fit the filter's own `match`**, so don't use `*` there. In 4.2.2 those records are lost; 5.2.1
  refuses to change the tag. Both log a warning about an infinite loop.
- The value has to be text, not a number (docs).
- In YAML, [routes](processors-and-routes.md) do this with less risk.

## `lua`

Runs a function for each record. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/lua)

This one hides e-mail addresses:

```hcl
filters = [
  {
    name  = "lua"
    match = "app.*"
    extra_properties = [
      { key = "call", value = "hide" },
      { key = "code", value = "function hide(tag, time, r) if type(r['log']) == 'string' then r['log'] = r['log']:gsub('[%w.+-]+@[%w.-]+', '***') end return 2, time, r end" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `call` | none | Name of the function. Required. |
| `code` | none | The code itself. |
| `script` | none | Or a file with the code, which has to be in the container. |
| `protected_mode` | `true` | An error in the code doesn't stop Fluent Bit. See below for what happens to the records. |
| `time_as_table` | `false` | Gives the time as `sec` and `nsec`, without rounding. |

The function returns three values: a code, the time and the record. The code is `-1` to drop the record, `0` to change
nothing, `1` for a new time and record, `2` for a new record with the same time.

- **`code` has to be on one line in a filter**, because classic format has no line breaks. In a
  [processor](processors-and-routes.md) it can have more, as a heredoc.
- **With code `0`, your changes are thrown away.** Return `2`.
- **An error on one record lets the whole block through unchanged in 4.2.2**, so also the records that were already
  cleaned. 5.x drops only that record. If the function removes personal data, call the code that does it with `pcall`, and
  return a record without the original text when that fails:
  `local ok, new = pcall(clean, r) if ok then return 2, time, new end return 2, time, { error = 'clean failed' }`.
- It is slower than the other filters. Don't use it for what `modify` or `grep` can do.

## `throttle`

Lets through a limited number of records and **drops the rest without a message**.
[Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/throttle)

```hcl
filters = [
  {
    name  = "throttle"
    match = "app.*"
    extra_properties = [
      { key = "rate", value = "1000" },
      { key = "window", value = "30" },
      { key = "interval", value = "1s" },
      { key = "print_status", value = "true" },
    ]
  },
]
```

| Setting | Default | What it does |
|---|---|---|
| `rate` | `1` | Average number of records per interval. |
| `window` | `5` | Number of intervals for that average. |
| `interval` | `1` | Length of an interval, such as `1s` or `1m`. |
| `print_status` | `false` | Logs how much it lets through. |

- **At once, it lets through `rate` × `window` records**: here 30,000. After that, it drops until the average is low enough.
- The default is one record per second. Always set `rate`.
- It counts all tags that fit `match` together. One noisy container then silences the others, so use a filter for each.

## Used less

- **`ecs`**: adds the cluster and task, for Fluent Bit as a daemon on EC2. `add` takes `field $TaskID` and may repeat. FireLens already
  does this itself. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/ecs-metadata)
- **`aws`**: adds the EC2 instance: `az` and `ec2_instance_id` are on, others such as `account_id` are off. It doesn't work
  on Fargate. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/aws-metadata)
- **`kubernetes`**: adds the pod's name, labels and annotations. The tag has to begin with `kube.` and contain the
  path of the file. `merge_log` (off) also parses JSON in `log`. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/kubernetes)
- **`type_converter`**: makes another type: `int_key`, `uint_key`, `float_key` or `str_key`, after the type it has now, with
  `field new_field type`. The types are `int`, `uint`, `float`, `string`, `hex`. The new name has to be different.
  [Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/type-converter)
- **`log_to_metrics`**: counts records or values as metrics. Needs `tag`, `metric_name`, `metric_description` and, for `gauge` and
  `histogram`, `value_field`. The result needs an output for metrics. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/log_to_metrics)
- **`expect`**: checks records while testing: `key_exists level`, `key_val_is_not_null level`. `action` is `warn` or
  `exit`. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/expect)
- **`stdout`**: prints records at this point and passes them on. Handy to see what a filter does.
  [Documentation](https://docs.fluentbit.io/manual/data-pipeline/filters/standard-output)

## The rest

[`checklist`](https://docs.fluentbit.io/manual/data-pipeline/filters/checklist) (is a value in a file?), [`geoip2`](https://docs.fluentbit.io/manual/data-pipeline/filters/geoip2-filter),
[`nightfall`](https://docs.fluentbit.io/manual/data-pipeline/filters/nightfall) (finds sensitive data through a paid service),
[`sysinfo`](https://docs.fluentbit.io/manual/data-pipeline/filters/sysinfo), [`wasm`](https://docs.fluentbit.io/manual/data-pipeline/filters/wasm).
