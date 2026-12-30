# Parsers: from text to fields

The warnings were tested in Fluent Bit 4.2.2 and 5.2.1, except where it says "(docs)": that comes from the
documentation.

- [Where a parser is used](#where-a-parser-is-used) · [Attributes](#attributes) · [JSON](#json) · [Regular expressions](#regular-expressions)
- [Time](#time) · [Text inside a field](#text-inside-a-field) · [Lines that belong together](#lines-that-belong-together) · [Other formats](#other-formats)

## Where a parser is used

Defining a parser does nothing yet. Name it in one of these places:

| Where | How | When |
|---|---|---|
| `tail` | `{ key = "parser", value = "app_json" }` | Every line of the file has this format. |
| Filter `parser` | `key_name` and `parser` | The text is in a field, such as `log` from FireLens. |
| Processor `parser` | The same, in `processors` of the input | A route needs the fields. YAML only. |

**Define each parser that you name, also `json`.** The parsers in Fluent Bit's documentation come from a
file that isn't loaded. If one is missing, `tail` logs `parser 'json' is not registered` and doesn't
parse anything. With the filter, Fluent Bit doesn't start.

Give each parser a name of its own. The module refuses two with the same name, because Fluent Bit doesn't
start with them, or (4.2.2 with the classic files) runs without your parsers.

With `classic_config`, the parsers are in the other file, `classic_parsers_config`. Load that too.

## Attributes

[Documentation](https://docs.fluentbit.io/manual/data-pipeline/parsers/configuring-parser)

| Attribute | Default | What it does |
|---|---|---|
| `format` | required | `json`, `regex`, `logfmt` or `ltsv`. |
| `regex` | none | Pattern with named groups. Required for `regex`. |
| `time_key` | none | Field with the time of the record. |
| `time_format` | none | How that time is written. |
| `time_keep` | `false` | `true` keeps the field after reading the time. |
| `time_offset` | none | Zone for times without one: `+0100`, `+01:00` or `Z`. The module refuses `+01` and `UTC`. |
| `types` | none | Types of the fields: `status:integer duration:float ok:bool`. |

In `extra_properties`: `skip_empty_values` (`true`), `time_strict` (`true`), `time_system_timezone`
(`false`), `logfmt_no_bare_keys` (`false`), and `decode_field` and `decode_field_as` for
[text inside a field](#text-inside-a-field). `time_zone` (`Europe/Amsterdam`) only works in 5.x (docs).

## JSON

[Documentation](https://docs.fluentbit.io/manual/data-pipeline/parsers/json)

```hcl
parsers = [
  {
    name        = "app_json"
    format      = "json"
    time_key    = "time"
    time_format = "%Y-%m-%dT%H:%M:%S.%L%z"
    time_keep   = true
  },
]
```

- It only reads a whole line that is one JSON object. Any text in front of it makes it fail, and the line stays
  as it was.
- Numbers stay numbers. `grep` can't match those: see [filters.md](filters.md#grep).

## Regular expressions

[Documentation](https://docs.fluentbit.io/manual/data-pipeline/parsers/regular-expression)

Each named group, `(?<name>…)`, becomes a field. For
`10.0.0.1 [02/Jan/2026:03:04:05 +0000] "GET /orders" 200`:

```hcl
parsers = [
  {
    name        = "access"
    format      = "regex"
    regex       = "^(?<client>\\S+) \\[(?<time>[^\\]]+)\\] \"(?<method>\\S+) (?<path>[^\"]*)\" (?<status>\\d+)$"
    time_key    = "time"
    time_format = "%d/%b/%Y:%H:%M:%S %z"
    types       = "status:integer"
  },
]
```

- **All values are text**, also numbers, unless you name them in `types`. That matters for destinations that calculate with
  them, such as OpenSearch and Datadog.
- In Terraform, write each `\` twice and `"` as `\"`.
- The syntax is Ruby's, so test the pattern in an editor for Ruby. If it doesn't fit, the line stays as it was,
  without an error.
- The module doesn't check the pattern. With a pattern that Fluent Bit can't read, the same happens as with two equal
  names.
- Begin with `^` and end with `$`. Prefer `[^"]*` to `.*`, which is slow on long lines.

## Time

Without `time_key`, a record gets the time at which Fluent Bit read it.

| The text | `time_format` |
|---|---|
| `2026-01-02T03:04:05Z`, `2026-01-02T03:04:05+01:00` | `%Y-%m-%dT%H:%M:%S%z` |
| `2026-01-02T03:04:05.123Z` | `%Y-%m-%dT%H:%M:%S.%L%z` |
| `2026-01-02 03:04:05,123` | `%Y-%m-%d %H:%M:%S,%L` |
| `02/Jan/2026:03:04:05 +0000` | `%d/%b/%Y:%H:%M:%S %z` |
| `1767323045.123` (seconds) | `%s.%L` |

`%L` is Fluent Bit's own addition, for the part after the seconds. Milliseconds since 1970 don't have a format; convert
those with `lua`.

- **If `time_format` doesn't fit, the record gets the current time.** Fluent Bit logs `invalid time format`. The rest
  of the record is parsed.
- **A time without a zone counts as UTC.** Logs in Dutch time are then an hour or two in the future. Set `time_offset`,
  or better: let the application log in UTC. `time_offset` doesn't know summer time.
- **The time field disappears from the record**, unless `time_keep` is `true`.
- A time without a fraction doesn't fit a format with `%L`. If your log has both, set `time_strict` to `false` (docs).

## Text inside a field

[Documentation](https://docs.fluentbit.io/manual/data-pipeline/parsers/decoders)

If a parsed field contains JSON as text, a decoder can open it:

```hcl
parsers = [
  {
    name   = "docker_json"
    format = "json"
    extra_properties = [
      { key = "decode_field_as", value = "escaped_utf8 log do_next" },
      { key = "decode_field_as", value = "json log" },
    ]
  },
]
```

`decode_field_as` replaces the value itself. `decode_field` puts the fields it finds next to the original (docs). The
decoders are `json`, `escaped`, `escaped_utf8` and `mysql_quoted`. After the field, `try_next` tries the next one if this
one fails, and `do_next` always continues.

Often a second `parser` filter on that field is easier to follow.

## Lines that belong together

[Documentation](https://docs.fluentbit.io/manual/data-pipeline/parsers/multiline-parsing)

A stack trace is many lines but one message. **For an application's log, use these rules of your own.** They
keep the log line and its stack trace together, for Java and Python, whatever the log line starts with: a line that starts
with a space, `Caused by`, `Traceback` or the name of an exception belongs to the line before it. The state `traceback` is there because the
exception of Python can have any name, such as `KeyboardInterrupt`: it is the first line after the indented ones.

```hcl
inputs = [
  {
    name = "tail"
    tag  = "app.log"
    extra_properties = [
      { key = "path", value = "/var/log/app/app.log" },
      { key = "multiline.parser", value = "app_multiline" },
    ]
  },
]

multiline_parsers = [
  {
    name          = "app_multiline"
    type          = "regex"
    flush_timeout = "1000"
    rules = [
      { state = "start_state", regex = "/^Traceback /", next_state = "traceback" },
      { state = "start_state", regex = "/^\\S/", next_state = "cont" },
      { state = "cont", regex = "/^Traceback /", next_state = "traceback" },
      { state = "cont", regex = "/^(\\s|$|Caused by: |Suppressed: |During handling of the above |The above exception was |[\\w.$]+(Exception|Error)\\b)/", next_state = "cont" },
      { state = "traceback", regex = "/^\\s/", next_state = "traceback" },
      { state = "traceback", regex = "/^[\\w.]+(:|$)/", next_state = "cont" },
    ]
  },
]

parsers = [
  {
    name        = "app_text"
    format      = "regex"
    regex       = "/^(?<time>\\S+ \\S+) (?<level>\\w+) (?<message>.*)/m"
    time_key    = "time"
    time_format = "%Y-%m-%d %H:%M:%S"
  },
]

filters = [
  {
    name  = "parser"
    match = "app.log"
    extra_properties = [
      { key = "key_name", value = "log" },
      { key = "parser", value = "app_text" },
      { key = "reserve_data", value = "true" },
    ]
  },
]
```

The filter turns the joined text into fields. Leave it and its parser out to keep the text in `log`.

- **Don't guess what a line starts with.** With a date in `start_state`, lines without one are never joined, such as those of
  `Exception in thread "main"`. Use a date only when every message starts with one. It then also joins lines of a message that start
  with other text, if the second rule is `"/^(?!\\d{4}-)/"`.
- **Built-in parsers cut off the log line.** `java` and `python` start at the exception, so
  `ERROR order failed` and its stack trace become two records. `go` and `ruby` exist too. They fit programs that print only the exception. Use one
  without defining it: `{ key = "multiline.parser", value = "java" }`.
- `docker` and `cri` are built in too, for files of a container runtime. `json`, for JSON over several lines, only exists in 5.x: 4.2.2
  doesn't start with it.

| Attribute | What it does |
|---|---|
| `name` | Must differ from the others in more than capitals, and can't be `docker`, `cri`, `go`, `java`, `python`, `ruby` or `json`. Those are built in, and Fluent Bit would ignore yours without a message, so the plan fails. |
| `type` | `regex` with `rules`; or `endswith` or `equal` with `match_string`. |
| `rules` | `state`, `regex` between slashes, `next_state`. After the last slash, only `i`, `m` and `x` can follow. The first `state` must be exactly `start_state`. A later one can hold several: `cont1,cont2`. |
| `match_string` | For `endswith` and `equal`: text that ends a message, such as `\`. |
| `flush_timeout` | Milliseconds to wait for a next line. 4 seconds by default (docs). |
| `key_content` | Field with the text, when the input already delivers fields. |
| `parser` | Parser for each single line before joining, such as Docker's JSON. |

- **From files, join in `tail`.** For records from FireLens or `forward`, use the
  [`multiline` filter](filters.md#multiline).
- **If each line is wrapped in JSON, as in Docker's own log files, set both `parser` and `key_content`:** `parser = "docker_json"` (a parser
  with format `json`) and `key_content = "log"`. Without them, no lines are joined, without a message.
- **The joined text ends with a line break.** Count on that in a pattern with `$`.
- `/…/m` lets `.` also match a line break, so that `message` contains the whole trace.
- The last message only arrives after `flush_timeout`, because Fluent Bit waits for more lines.

## Other formats

- **`logfmt`**: `level=info msg="a b"`. A key without a value becomes `true`, unless `logfmt_no_bare_keys` is on.
  [Documentation](https://docs.fluentbit.io/manual/data-pipeline/parsers/logfmt)
- **`ltsv`**: `level:info<tab>msg:a`. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/parsers/ltsv)
- **`cri`**: the format of containerd and CRI-O. In 4.2.2 it isn't a `format`, and the module doesn't accept it. Use the
  built-in `cri` in `multiline.parser`. [Documentation](https://docs.fluentbit.io/manual/data-pipeline/parsers/cri)
