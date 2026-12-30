# terraform-fluentbit-config-renderer

Renders [Fluent Bit](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit) configuration from Terraform variables, in classic and YAML format. It creates no resources: you get strings to put in S3, a mounted file or a container image.

## Which output to use

| Where Fluent Bit runs | Use | How to load it |
|---|---|---|
| ECS with FireLens | `classic_config` and `classic_parsers_config` | Two files in S3, loaded by the AWS `init-` image. Set only `filters` and `parsers`; FireLens generates the rest. See [examples/ecs-firelens](./examples/ecs-firelens/). |
| Anywhere else | `yaml_config` | One file: `fluent-bit -c fluent-bit.yaml` |
| Anywhere else, classic format | `classic_config` and `classic_parsers_config` | `fluent-bit -R parsers.conf -c fluent-bit.conf`, or point `service.parsers_file` at the parsers file |

- **YAML does not work with the AWS init image.** It includes your files in a classic configuration, and Fluent Bit then refuses to start.
- **Classic is on its way out.** Fluent Bit [deprecates it at the end of 2026](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit), but version 5.2 still runs it. Use YAML where you can.
- **Classic parsers need to be loaded.** If you save `classic_parsers_config` but don't load it, the parsers you refer to don't exist.

## Usage

The module is in our private Terraform registry. `terraform init` needs a login for it: [on your own machine or in GitHub Actions](https://github.com/OmronHealthCare-OHI/terraform-credentials-registry#readme). Without one, use the module from GitHub: `git::https://github.com/Luscii/terraform-fluentbit-config-renderer?ref=<version>`.

### Minimal

```hcl
module "fluent_bit" {
  source  = "registry.connectstudios.com/luscii/config-renderer/fluentbit"
  version = "1.0.0"

  inputs = [
    {
      name = "tail"
      tag  = "app.logs"
      extra_properties = [
        { key = "Path", value = "/var/log/*.log" },
      ]
    }
  ]

  outputs_ = [{ name = "stdout" }]
}
```

`classic_config` is then:

```ini
[INPUT]
    Name tail
    Tag  app.logs
    Path /var/log/*.log

[OUTPUT]
    Name  stdout
    Match *
```

The variable is called `outputs_`, with an underscore, to keep it apart from Terraform's own outputs.

### Plugin settings

Settings that every plugin shares have their own attribute, such as `tag`, `match` and `log_level`. Everything else goes in `extra_properties`, a list of keys and values. The order is kept, and a key may repeat:

```hcl
filters = [
  {
    name = "modify"
    extra_properties = [
      { key = "Rename", value = "msg message" },
      { key = "Add", value = "team platform" },
      { key = "Add", value = "source php" },
    ]
  }
]
```

In `inputs`, `filters` and `outputs_`, put entries with the same key next to each other. In YAML they become one list (`Add: ["team platform", "source php"]`). If something else has to happen in between, use two filters.

Fluent Bit doesn't accept such a list in `service`, `parsers` and `multiline_parsers`, so there the YAML repeats the key. Fluent Bit reads that correctly, but a strict YAML parser such as `yamldecode()` rejects it.

### Multiline logs

```hcl
multiline_parsers = [
  {
    name = "java-stack"
    type = "regex"
    rules = [
      {
        state      = "start_state"
        regex      = "/^\\d{4}-\\d{2}-\\d{2} /"
        next_state = "cont"
      },
      {
        state      = "cont"
        regex      = "/^(\\s+at |Caused by: |[\\w.]+(Exception|Error))/"
        next_state = "cont"
      }
    ]
  }
]
```

Write the pattern between slashes, as Fluent Bit should see it. The module adds the quotes that classic format needs. Refer to the parser from an input with the key `multiline.parser`.

When each line is wrapped in JSON, as Docker does in its log files, also set `parser` to a parser with format `json`, and `key_content` to the field with the text. Without both, no lines are joined, and Fluent Bit gives no error. See [this test case](tests/runtime/multiline-json/case.tfvars).

### Processors and routes (YAML only)

A **processor** changes the records of one input or output, without tag matching. A **route** sends a record to an output based on its content:

```hcl
parsers = [{ name = "json", format = "json" }]

inputs = [
  {
    name = "tail"
    tag  = "app"
    extra_properties = [
      { key = "Path", value = "/var/log/app.log" },
    ]

    processors = [
      {
        name = "parser"
        extra_properties = [
          { key = "key_name", value = "log" },
          { key = "parser", value = "json" },
        ]
      }
    ]

    routes = [
      {
        name      = "errors"
        condition = { rules = [{ field = "$level", op = "in", values = ["error", "fatal"] }] }
        outputs   = ["alerts"]
      },
      { name = "other", default = true, outputs = ["archive"] },
    ]
  }
]

outputs_ = [
  { name = "stdout", alias = "alerts" },
  { name = "stdout", alias = "archive" },
]
```

- **The classic outputs are `null`** as soon as you use either one, because classic format has neither. So you can't use them with the AWS init image.
- **You need Fluent Bit 4.2 or later.** AWS for Fluent Bit 3.6.0 has 5.2.1, and 3.2.0 has 4.2.2.
- **Parse in a processor, not in a filter.** Filters run after routing, so a route doesn't see what they change.
- **To a filter, the tag of a routed record is the name of its route.** For the route `errors`, a filter needs `match = "errors"`. With the tag of the input, the filter doesn't change the record, and Fluent Bit gives no error. Don't use `"*"` for `rewrite_tag`: it sends every record twice then.
- **A record that a filter sends out again follows its tag, not the routes.** `rewrite_tag` does that. Give the output for those records a `match`, and give the outputs in the routes one too, because their default `*` also fits. See [this test case](tests/runtime/routes-and-filters/case.tfvars).
- **Join lines in the input, not with the filter `multiline`.** With routes, the filter sends the joined record out again with the name of the route as its tag. If no output matches that, the lines are lost, and Fluent Bit gives no error.
- **Every input with routes needs a default route.** It gets the records that no other route takes. To drop those, send them to an output with `name = "null"`.
- **Within one input, an output can be in one route only.** Fluent Bit sends it the records of one of the routes and loses the others. To send errors to `alerts` and everything to an archive, make two outputs for the archive, each with its own `alias`: `archive-errors` next to `alerts`, and `archive` in the default route. Give two `s3` outputs their own `store_dir` too. Otherwise they share a directory for their buffers, and log errors when Fluent Bit stops.
- **Give an input with routes its own `alias`** when another input has the same plugin, such as two `tail` inputs. Without it, Fluent Bit 4.2 gives the routes to the first of them.
- **An input without routes still uses tags.** Its records go to every output whose `match` fits, and the default is `*`. Set `match` on an output that should only get routed records.
- **Only `content_modifier` takes a condition.** Fluent Bit 4.2 ignores a condition on a filter that you use as a processor, and changes every record.

See [examples/routing](./examples/routing/).

## What is checked

`terraform plan` fails on mistakes that Fluent Bit only reports when the container starts, or doesn't report at all:

- an unknown `log_level`, parser `format` or multiline `type`
- a `regex` parser without a `regex`
- multiline rules that don't begin with `start_state`, or that point to a state that doesn't exist
- a multiline rule with an empty state in its list, or with a `regex` that isn't between slashes
- an `extra_properties` entry with an invalid key, an empty value, or a key that has its own attribute
- a `retry_limit` that Fluent Bit doesn't know, such as `0` or `unlimited`. It then drops the records after one retry
- a line break in a value, except in a processor, and an empty value in any attribute, also in the name of a processor or route
- two parsers with the same name, and two multiline parsers whose names differ only in capitals. Fluent Bit ignores the second one
- a multiline parser with the name of a built-in one, such as `java`. Fluent Bit ignores yours
- a `time_offset` that isn't like `+0200`
- a route to an alias that doesn't exist, isn't unique, or is also a name that Fluent Bit uses for another output, an output in two routes of one input, and an output that gets no records because no route uses it (unless it has its own `match`, for records that a filter such as `rewrite_tag` sends out again)
- a missing default route
- an input with routes that Fluent Bit 4.2 can confuse with another input
- an `alias` of an input or output with spaces around it, or, when an input has routes, with a `${VAR}` in it
- a condition with an unknown `op`, a field without `$`, or a `${VAR}`, which Fluent Bit doesn't replace there

Plugin names, plugin settings and regular expressions are not checked. For those, run the rendered files through Fluent Bit. If it can't read a regular expression in a condition, the condition never matches and you get no error.

## For AI assistants

The module has a [skill](./skill/SKILL.md): how to write a configuration for this module, which plugins and settings to use, what loses log lines without a message, and how to find out why logs don't arrive. An assistant that is connected to the registry over MCP reads it from there, for the version you use.

## Examples

- [basic](./examples/basic/): one input, one output
- [complete](./examples/complete/): every section type
- [ecs-firelens](./examples/ecs-firelens/): an ECS task that loads its filters and parsers from S3
- [routing](./examples/routing/): errors to one output, the rest to another (YAML only)

## Testing

```bash
terraform init
```

```bash
terraform test
```

```bash
./scripts/test-runtime.sh
```

```bash
./scripts/validate-examples.sh
```

```bash
./scripts/validate-skill.py
```

`terraform test` checks the rendered text and the validations. `test-runtime.sh` needs Docker and `jq`. It starts real Fluent Bit containers, feeds them log lines, and compares the records that come out. It takes about half a minute once the images are downloaded, and CI runs the same scripts on every pull request.

It covers:

- both formats (processors and routes: only YAML), on Fluent Bit 5.2.1 (AWS for Fluent Bit 3.6.0, for ECS), 4.2.2 (the older AWS image 3.2.0) and 5.2.2
- the ECS startup, through the real init images of AWS for Fluent Bit 3.6.0 and 3.2.0. The files come from disk instead of S3.

`validate-skill.py` checks the skill: its examples start, its settings and defaults exist in both AWS versions, and Fluent Bit does what the warnings say. It needs Docker and Python 3.11. If you change an input or a Fluent Bit version, it shows what to change in the skill. To check a part, name it, such as `./scripts/validate-skill.py tables`.

To test your own configuration, add a directory to [tests/runtime](./tests/runtime/) with three files, then run `./scripts/test-runtime.sh <directory>`:

| File | Contents |
|---|---|
| `case.tfvars` | The module input. The `tail` input reads `/case/input.log`; the output is `stdout` with `Format` set to `json_lines`. |
| `input.log` | The log lines to send |
| `expected.jsonl` | The records that should come out, in order. At least one, otherwise the case also passes when nothing is read. Include `date` only if the case is about time parsing. |

If the case uses processors or routes, add an empty file named `yaml-only`. To show which output received a record, let each output add a field `output` with a processor, as in [routes](./tests/runtime/routes/case.tfvars). The records are then compared per output.

Other `.conf` files in the directory are available to the case in `/case`. For an ECS case, add a `firelens.conf` with the input and output that FireLens would generate.

To try another version, set `FLUENT_BIT_IMAGES="fluent/fluent-bit:<version>"`.

## Reference

<!-- BEGIN_TF_DOCS -->
### Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.3.2 |

### Providers

No providers.

### Modules

No modules.

### Resources

No resources.

### Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_filters"></a> [filters](#input\_filters) | List of Fluent Bit FILTER sections. Each entry defines a<br/>processing step (e.g., grep, modify, kubernetes). The name<br/>attribute specifies the plugin. Use match or match\_regex to<br/>select which records to process; match\_regex wins when both are<br/>set. Use extra\_properties for plugin-specific settings. It is an<br/>ordered list, and a key may repeat (e.g. Exclude for grep, Add<br/>for modify). | <pre>list(object({<br/>    name        = string<br/>    match       = optional(string, "*")<br/>    match_regex = optional(string)<br/>    alias       = optional(string)<br/>    log_level   = optional(string)<br/>    extra_properties = optional(list(object({<br/>      key   = string<br/>      value = string<br/>    })), [])<br/>  }))</pre> | `[]` | no |
| <a name="input_inputs"></a> [inputs](#input\_inputs) | List of Fluent Bit INPUT sections. Each entry defines a data<br/>source (e.g., tail, forward, syslog). The name attribute<br/>specifies the plugin. Use extra\_properties for plugin-specific<br/>settings (e.g., Path for tail, Port for forward); it is an<br/>ordered list, and a key may repeat.<br/><br/>processors and routes exist in YAML only: using them makes both<br/>classic outputs null. They need Fluent Bit 4.2 or later.<br/><br/>processors change the log records of this input, in order, without<br/>tag matching. The name is a processor (e.g., content\_modifier) or a<br/>filter (e.g., parser, modify). Values may contain line breaks, for<br/>example for Lua code. Only content\_modifier takes a condition.<br/><br/>routes send each log record to outputs, named by their alias, when<br/>the condition is true. A record can take several routes. Exactly one<br/>route needs default = true; it gets the records that no other route<br/>takes. To drop those, send them to an output with the plugin "null".<br/>Within one input, an output can be in one route only. Give an input<br/>with routes its own alias when another input has the same plugin.<br/>Filters run after routing, so parse the fields that a route needs in<br/>a processor. To a filter, the tag of a routed record is the name of<br/>its route, so match on that. An input without routes sends to every output whose<br/>match fits, also to the outputs that routes use.<br/><br/>A condition combines its rules with op "and" (default) or "or". Each<br/>rule has a field ("$level", "$kubernetes['namespace\_name']") and an<br/>op: eq, neq, gt, gte, lt, lte, regex or not\_regex with one value, or<br/>in or not\_in with a list of values. A regular expression that Fluent<br/>Bit can't read never matches and gives no error, so test it. | <pre>list(object({<br/>    name          = string<br/>    tag           = optional(string)<br/>    alias         = optional(string)<br/>    log_level     = optional(string)<br/>    mem_buf_limit = optional(string)<br/>    storage_type  = optional(string)<br/>    routable      = optional(bool)<br/>    threaded      = optional(bool)<br/>    extra_properties = optional(list(object({<br/>      key   = string<br/>      value = string<br/>    })), [])<br/>    processors = optional(list(object({<br/>      name = string<br/>      extra_properties = optional(list(object({<br/>        key   = string<br/>        value = string<br/>      })), [])<br/>      condition = optional(object({<br/>        op = optional(string, "and")<br/>        rules = list(object({<br/>          field  = string<br/>          op     = string<br/>          value  = optional(string)<br/>          values = optional(list(string))<br/>        }))<br/>      }))<br/>    })), [])<br/>    routes = optional(list(object({<br/>      name    = string<br/>      default = optional(bool, false)<br/>      outputs = list(string)<br/>      condition = optional(object({<br/>        op = optional(string, "and")<br/>        rules = list(object({<br/>          field  = string<br/>          op     = string<br/>          value  = optional(string)<br/>          values = optional(list(string))<br/>        }))<br/>      }))<br/>    })), [])<br/>  }))</pre> | `[]` | no |
| <a name="input_multiline_parsers"></a> [multiline\_parsers](#input\_multiline\_parsers) | List of Fluent Bit MULTILINE\_PARSER sections. Each entry<br/>defines a multiline log parser with state machine rules. The<br/>type attribute must be one of: regex, endswith, equal (or eq).<br/>Type regex needs rules; the other types need match\_string.<br/>The name must be unique, ignoring capitals, and not that of a<br/>built-in parser: docker, cri, go, java, python, ruby or json.<br/>Rules define state transitions: state is the current state<br/>name (first rule must use "start\_state"), regex is the match<br/>pattern between slashes ("/^\\s+at /"), and next\_state is the<br/>state of the rule that matches the lines that follow. A later rule<br/>can have several states: "cont1,cont2". Write the<br/>pattern as Fluent Bit should see it; the module does the quoting. | <pre>list(object({<br/>    name          = string<br/>    type          = string<br/>    match_string  = optional(string)<br/>    parser        = optional(string)<br/>    key_content   = optional(string)<br/>    flush_timeout = optional(string)<br/>    rules = optional(list(object({<br/>      state      = string<br/>      regex      = string<br/>      next_state = string<br/>    })), [])<br/>    extra_properties = optional(list(object({<br/>      key   = string<br/>      value = string<br/>    })), [])<br/>  }))</pre> | `[]` | no |
| <a name="input_outputs_"></a> [outputs\_](#input\_outputs\_) | List of Fluent Bit OUTPUT sections. The trailing underscore keeps<br/>the name apart from Terraform's own outputs. Each entry defines a<br/>destination (e.g., cloudwatch\_logs, s3, stdout). The name<br/>attribute specifies the plugin. Use match or match\_regex to<br/>select which records to send; match\_regex wins when both are set.<br/>Fluent Bit retries once and then drops the records; retry\_limit<br/>changes that to a number, no\_limits or no\_retries.<br/>Use extra\_properties for plugin-specific settings (e.g., region,<br/>log\_group\_name); it is an ordered list, and a key may repeat.<br/>Routes in inputs refer to an output by its alias.<br/><br/>processors change the log records for this output only. They work<br/>like the processors in inputs, exist in YAML only, and make both<br/>classic outputs null. | <pre>list(object({<br/>    name        = string<br/>    match       = optional(string, "*")<br/>    match_regex = optional(string)<br/>    alias       = optional(string)<br/>    log_level   = optional(string)<br/>    retry_limit = optional(string)<br/>    workers     = optional(number)<br/>    extra_properties = optional(list(object({<br/>      key   = string<br/>      value = string<br/>    })), [])<br/>    processors = optional(list(object({<br/>      name = string<br/>      extra_properties = optional(list(object({<br/>        key   = string<br/>        value = string<br/>      })), [])<br/>      condition = optional(object({<br/>        op = optional(string, "and")<br/>        rules = list(object({<br/>          field  = string<br/>          op     = string<br/>          value  = optional(string)<br/>          values = optional(list(string))<br/>        }))<br/>      }))<br/>    })), [])<br/>  }))</pre> | `[]` | no |
| <a name="input_parsers"></a> [parsers](#input\_parsers) | List of Fluent Bit PARSER sections. Each entry defines a log<br/>parser. The format attribute must be one of: json, regex,<br/>ltsv, logfmt. When format is "regex", the regex attribute is<br/>required. Use extra\_properties for less common settings like<br/>Decode\_Field, Skip\_Empty\_Values, etc.; it is an ordered list, and<br/>a key may repeat. | <pre>list(object({<br/>    name        = string<br/>    format      = string<br/>    regex       = optional(string)<br/>    time_key    = optional(string)<br/>    time_format = optional(string)<br/>    time_keep   = optional(bool)<br/>    time_offset = optional(string)<br/>    types       = optional(string)<br/>    extra_properties = optional(list(object({<br/>      key   = string<br/>      value = string<br/>    })), [])<br/>  }))</pre> | `[]` | no |
| <a name="input_service"></a> [service](#input\_service) | Fluent Bit SERVICE section. Controls global engine behavior.<br/>At most one SERVICE section is allowed per configuration.<br/>Use extra\_properties for less common settings like daemon,<br/>dns.mode, scheduler.*, storage.sync, etc. extra\_properties is an<br/>ordered list, and a key may repeat (e.g. parsers\_file). | <pre>object({<br/>    flush        = optional(string)<br/>    grace        = optional(number)<br/>    log_level    = optional(string, "info")<br/>    log_file     = optional(string)<br/>    http_server  = optional(string)<br/>    http_listen  = optional(string)<br/>    http_port    = optional(number)<br/>    parsers_file = optional(string)<br/>    storage_path = optional(string)<br/>    extra_properties = optional(list(object({<br/>      key   = string<br/>      value = string<br/>    })), [])<br/>  })</pre> | `null` | no |

### Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_classic_config"></a> [classic\_config](#output\_classic\_config) | Rendered Fluent Bit main configuration in classic INI-style format (SERVICE, INPUT, FILTER, OUTPUT sections). Null when inputs or outputs\_ use processors or routes, which classic format does not have. |
| <a name="output_classic_parsers_config"></a> [classic\_parsers\_config](#output\_classic\_parsers\_config) | Rendered Fluent Bit parsers configuration in classic INI-style format (PARSER, MULTILINE\_PARSER sections). Save it as a separate file and load it with service.parsers\_file or the -R flag; the AWS init image adds -R by itself. Without that, Fluent Bit does not know these parsers. Null when inputs or outputs\_ use processors or routes, which classic format does not have. |
| <a name="output_yaml_config"></a> [yaml\_config](#output\_yaml\_config) | Rendered Fluent Bit configuration in YAML format (all sections in one file), including processors and routes. |
<!-- END_TF_DOCS -->
