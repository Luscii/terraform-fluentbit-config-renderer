variable "service" {
  type = object({
    flush        = optional(string)
    grace        = optional(number)
    log_level    = optional(string, "info")
    log_file     = optional(string)
    http_server  = optional(string)
    http_listen  = optional(string)
    http_port    = optional(number)
    parsers_file = optional(string)
    storage_path = optional(string)
    extra_properties = optional(list(object({
      key   = string
      value = string
    })), [])
  })
  default     = null
  description = <<-EOT
    Fluent Bit SERVICE section. Controls global engine behavior.
    At most one SERVICE section is allowed per configuration.
    Use extra_properties for less common settings like daemon,
    dns.mode, scheduler.*, storage.sync, etc. extra_properties is an
    ordered list, and a key may repeat (e.g. parsers_file).
  EOT

  validation {
    condition = var.service == null ? true : contains(
      ["off", "error", "warn", "info", "debug", "trace"],
      var.service.log_level
    )
    error_message = "log_level must be one of: off, error, warn, info, debug, trace."
  }

  validation {
    condition = alltrue([
      for p in(var.service == null ? [] : var.service.extra_properties) :
      can(regex("^[A-Za-z_][A-Za-z0-9_.-]*$", p.key)) && trimspace(p.value) != ""
    ])
    error_message = "Each extra_properties entry needs a key of letters, digits, '_', '.' or '-', and a non-empty value."
  }

  validation {
    condition = length(setintersection(
      [for p in(var.service == null ? [] : var.service.extra_properties) : lower(p.key)],
      ["flush", "grace", "log_level", "log_file", "http_server", "http_listen", "http_port", "storage.path"]
    )) == 0
    error_message = "extra_properties must not repeat a setting that has its own attribute: flush, grace, log_level, log_file, http_server, http_listen, http_port, storage_path."
  }
}

variable "inputs" {
  type = list(object({
    name          = string
    tag           = optional(string)
    alias         = optional(string)
    log_level     = optional(string)
    mem_buf_limit = optional(string)
    storage_type  = optional(string)
    routable      = optional(bool)
    threaded      = optional(bool)
    extra_properties = optional(list(object({
      key   = string
      value = string
    })), [])
    processors = optional(list(object({
      name = string
      extra_properties = optional(list(object({
        key   = string
        value = string
      })), [])
      condition = optional(object({
        op = optional(string, "and")
        rules = list(object({
          field  = string
          op     = string
          value  = optional(string)
          values = optional(list(string))
        }))
      }))
    })), [])
    routes = optional(list(object({
      name    = string
      default = optional(bool, false)
      outputs = list(string)
      condition = optional(object({
        op = optional(string, "and")
        rules = list(object({
          field  = string
          op     = string
          value  = optional(string)
          values = optional(list(string))
        }))
      }))
    })), [])
  }))
  default     = []
  description = <<-EOT
    List of Fluent Bit INPUT sections. Each entry defines a data
    source (e.g., tail, forward, syslog). The name attribute
    specifies the plugin. Use extra_properties for plugin-specific
    settings (e.g., Path for tail, Port for forward); it is an
    ordered list, and a key may repeat.

    processors and routes exist in YAML only: using them makes both
    classic outputs null. They need Fluent Bit 4.2 or later.

    processors change the log records of this input, in order, without
    tag matching. The name is a processor (e.g., content_modifier) or a
    filter (e.g., parser, modify). Values may contain line breaks, for
    example for Lua code. Only content_modifier takes a condition.

    routes send each log record to outputs, named by their alias, when
    the condition is true. A record can take several routes. Exactly one
    route needs default = true; it gets the records that no other route
    takes. To drop those, send them to an output with the plugin "null".
    Within one input, an output can be in one route only. Give an input
    with routes its own alias when another input has the same plugin.
    Filters run after routing, so parse the fields that a route needs in
    a processor. To a filter, the tag of a routed record is the name of
    its route, so match on that. An input without routes sends to every output whose
    match fits, also to the outputs that routes use.

    A condition combines its rules with op "and" (default) or "or". Each
    rule has a field ("$level", "$kubernetes['namespace_name']") and an
    op: eq, neq, gt, gte, lt, lte, regex or not_regex with one value, or
    in or not_in with a list of values. A regular expression that Fluent
    Bit can't read never matches and gives no error, so test it.
  EOT

  validation {
    condition = alltrue([
      for s in var.inputs : s.log_level == null ? true : contains(["off", "error", "warn", "info", "debug", "trace"], s.log_level)
    ])
    error_message = "log_level must be one of: off, error, warn, info, debug, trace."
  }

  validation {
    condition = alltrue(flatten([
      for s in var.inputs : [
        for p in s.extra_properties :
        can(regex("^[A-Za-z_][A-Za-z0-9_.-]*$", p.key)) && trimspace(p.value) != ""
      ]
    ]))
    error_message = "Each extra_properties entry needs a key of letters, digits, '_', '.' or '-', and a non-empty value."
  }

  validation {
    condition = alltrue([
      for s in var.inputs : length(setintersection(
        [for p in s.extra_properties : lower(p.key)],
        ["name", "tag", "alias", "log_level", "mem_buf_limit", "storage.type", "routable", "threaded", "processors", "routes"]
      )) == 0
    ])
    error_message = "extra_properties must not repeat a setting that has its own attribute: name, tag, alias, log_level, mem_buf_limit, storage_type, routable, threaded, processors, routes."
  }

  validation {
    condition = alltrue([
      for s in var.inputs : length([
        for i, p in s.extra_properties : p
        if i == 0 ? true : lower(p.key) != lower(s.extra_properties[i - 1].key)
      ]) == length(distinct([for p in s.extra_properties : lower(p.key)]))
    ])
    error_message = "Entries with the same key must follow each other in extra_properties: YAML renders them as one list. Use two sections when the order in between matters."
  }

  validation {
    condition = alltrue(flatten([
      for p in flatten(var.inputs[*].processors) : [
        for e in p.extra_properties :
        can(regex("^[A-Za-z_][A-Za-z0-9_.-]*$", e.key)) && trimspace(e.value) != ""
      ]
    ]))
    error_message = "Each extra_properties entry of a processor needs a key of letters, digits, '_', '.' or '-', and a non-empty value."
  }

  validation {
    condition     = alltrue([for p in flatten(var.inputs[*].processors) : trimspace(p.name) != ""])
    error_message = "A processor needs a name: Fluent Bit doesn't start with an empty one."
  }

  validation {
    condition = alltrue([
      for p in flatten(var.inputs[*].processors) :
      length(setintersection([for e in p.extra_properties : lower(e.key)], ["name", "condition"])) == 0
    ])
    error_message = "extra_properties of a processor must not repeat a setting that has its own attribute: name, condition."
  }

  validation {
    condition = alltrue([
      for p in flatten(var.inputs[*].processors) : length([
        for i, e in p.extra_properties : e
        if i == 0 ? true : lower(e.key) != lower(p.extra_properties[i - 1].key)
      ]) == length(distinct([for e in p.extra_properties : lower(e.key)]))
    ])
    error_message = "Entries with the same key must follow each other in extra_properties of a processor: YAML renders them as one list. Use two processors when the order in between matters."
  }

  validation {
    condition = alltrue([
      for p in flatten(var.inputs[*].processors) : p.condition == null || p.name == "content_modifier"
    ])
    error_message = "Only the processor content_modifier takes a condition. Fluent Bit 4.2 ignores the condition of a filter that is used as a processor, and changes every record."
  }

  validation {
    condition = alltrue([
      for c in flatten([
        for s in var.inputs : [
          for c in concat(s.processors[*].condition, s.routes[*].condition) : c if c != null
        ]
      ]) : contains(["and", "or"], c.op) && length(c.rules) > 0
    ])
    error_message = "A condition needs at least one rule, and its op must be \"and\" or \"or\"."
  }

  validation {
    condition = alltrue([
      for r in flatten([
        for s in var.inputs : [
          for c in concat(s.processors[*].condition, s.routes[*].condition) : c.rules if c != null
        ]
        ]) : (
        contains(["eq", "neq", "gt", "gte", "lt", "lte", "regex", "not_regex", "in", "not_in"], r.op)
      )
    ])
    error_message = "The op of a rule must be one of: eq, neq, gt, gte, lt, lte, regex, not_regex, in, not_in. With another op, a route never matches."
  }

  validation {
    condition = alltrue([
      for r in flatten([
        for s in var.inputs : [
          for c in concat(s.processors[*].condition, s.routes[*].condition) : c.rules if c != null
        ]
        ]) : (
        startswith(r.field, "$")
      )
    ])
    error_message = "The field of a rule must start with $, for example \"$level\". Without it, the rule never matches."
  }

  validation {
    condition = alltrue([
      for r in flatten([
        for s in var.inputs : [
          for c in concat(s.processors[*].condition, s.routes[*].condition) : c.rules if c != null
        ]
        ]) : (
        contains(["in", "not_in"], r.op)
        ? r.value == null && length(r.values == null ? [] : r.values) > 0 && alltrue([for v in r.values == null ? [] : r.values : v != null])
        : r.value != null && r.values == null
      )
    ])
    error_message = "A rule with op in or not_in needs values (a list, without null) and no value; every other op needs value and no values."
  }

  validation {
    condition = alltrue([
      for r in flatten([
        for s in var.inputs : [
          for c in concat(s.processors[*].condition, s.routes[*].condition) : c.rules if c != null
        ]
        ]) : (
        contains(["gt", "gte", "lt", "lte"], r.op) && r.value != null
        ? can(regex("^-?[0-9]+(\\.[0-9]+)?$", r.value))
        : true
      )
    ])
    error_message = "A rule with op gt, gte, lt or lte needs a number as its value."
  }

  validation {
    condition = alltrue([
      for r in flatten([
        for s in var.inputs : [
          for c in concat(s.processors[*].condition, s.routes[*].condition) : c.rules if c != null
        ]
        ]) : (
        contains(["regex", "not_regex"], r.op)
        ? true
        : !anytrue([for v in concat([r.value], r.values == null ? [] : r.values) : can(regex("\\$\\{", v))])
      )
    ])
    error_message = "Fluent Bit does not replace $${VAR} in the value of a rule, so the rule never matches. Pass the value from Terraform instead."
  }

  validation {
    condition     = alltrue([for r in flatten(var.inputs[*].routes) : trimspace(r.name) != ""])
    error_message = "A route needs a name: with an empty one, Fluent Bit loses the records without an error."
  }

  validation {
    condition = alltrue([
      for s in var.inputs : length(distinct(s.routes[*].name)) == length(s.routes)
    ])
    error_message = "Each route needs a name that is unique within its input."
  }

  validation {
    condition = alltrue([
      for s in var.inputs : length(s.routes) == 0 || length([for r in s.routes : r if r.default]) == 1
    ])
    error_message = "An input with routes needs exactly one route with default = true. Without it, records that no route takes are lost. To drop them on purpose, send the default route to an output with the plugin \"null\"."
  }

  validation {
    condition = alltrue([
      for r in flatten(var.inputs[*].routes) : r.default == (r.condition == null)
    ])
    error_message = "A route needs either a condition or default = true, not both."
  }

  validation {
    condition = alltrue([
      for r in flatten(var.inputs[*].routes) : length(r.outputs) > 0 && alltrue([for o in r.outputs : o != null])
    ])
    error_message = "A route needs at least one output, and none of them can be null."
  }

  validation {
    condition = alltrue([
      for s in var.inputs :
      length(distinct(flatten(s.routes[*].outputs))) == length(flatten([for r in s.routes : distinct(r.outputs)]))
    ])
    error_message = "Two routes of one input can't name the same output: Fluent Bit sends it the records of only one of them, and the others are lost. Use two outputs with the same destination, each with its own alias."
  }

  # Without this, the next check could miss that two aliases are the same.
  validation {
    condition = alltrue([
      for s in var.inputs : s.alias == null ? true : can(regex("^\\S(.*\\S)?$", s.alias))
    ])
    error_message = "An alias must not be empty or have spaces around it: Fluent Bit doesn't start with an empty one, and 4.2 ignores the spaces."
  }

  # Fluent Bit 4.2 looks up the input of a set of routes by alias, or without
  # one by plugin name, and takes the first that fits.
  validation {
    condition = alltrue([
      for s in var.inputs : length(s.routes) == 0 || length([
        for i in var.inputs : i if s.alias == null ? lower(i.name) == s.name : i.alias == s.alias
      ]) == 1
    ])
    error_message = "An input with routes needs an alias that no other input has. Only an input that is the only one with its plugin, written in lower case, can do without. Otherwise Fluent Bit 4.2 can give the routes to another input, or to none."
  }
}

variable "filters" {
  type = list(object({
    name        = string
    match       = optional(string, "*")
    match_regex = optional(string)
    alias       = optional(string)
    log_level   = optional(string)
    extra_properties = optional(list(object({
      key   = string
      value = string
    })), [])
  }))
  default     = []
  description = <<-EOT
    List of Fluent Bit FILTER sections. Each entry defines a
    processing step (e.g., grep, modify, kubernetes). The name
    attribute specifies the plugin. Use match or match_regex to
    select which records to process; match_regex wins when both are
    set. Use extra_properties for plugin-specific settings. It is an
    ordered list, and a key may repeat (e.g. Exclude for grep, Add
    for modify).
  EOT

  validation {
    condition = alltrue([
      for s in var.filters : s.log_level == null ? true : contains(["off", "error", "warn", "info", "debug", "trace"], s.log_level)
    ])
    error_message = "log_level must be one of: off, error, warn, info, debug, trace."
  }

  validation {
    condition = alltrue(flatten([
      for s in var.filters : [
        for p in s.extra_properties :
        can(regex("^[A-Za-z_][A-Za-z0-9_.-]*$", p.key)) && trimspace(p.value) != ""
      ]
    ]))
    error_message = "Each extra_properties entry needs a key of letters, digits, '_', '.' or '-', and a non-empty value."
  }

  validation {
    condition = alltrue([
      for s in var.filters : length(setintersection(
        [for p in s.extra_properties : lower(p.key)],
        ["name", "match", "match_regex", "alias", "log_level"]
      )) == 0
    ])
    error_message = "extra_properties must not repeat a setting that has its own attribute: name, match, match_regex, alias, log_level."
  }

  validation {
    condition = alltrue([
      for s in var.filters : length([
        for i, p in s.extra_properties : p
        if i == 0 ? true : lower(p.key) != lower(s.extra_properties[i - 1].key)
      ]) == length(distinct([for p in s.extra_properties : lower(p.key)]))
    ])
    error_message = "Entries with the same key must follow each other in extra_properties: YAML renders them as one list. Use two sections when the order in between matters."
  }
}

variable "outputs_" {
  type = list(object({
    name        = string
    match       = optional(string, "*")
    match_regex = optional(string)
    alias       = optional(string)
    log_level   = optional(string)
    retry_limit = optional(string)
    workers     = optional(number)
    extra_properties = optional(list(object({
      key   = string
      value = string
    })), [])
    processors = optional(list(object({
      name = string
      extra_properties = optional(list(object({
        key   = string
        value = string
      })), [])
      condition = optional(object({
        op = optional(string, "and")
        rules = list(object({
          field  = string
          op     = string
          value  = optional(string)
          values = optional(list(string))
        }))
      }))
    })), [])
  }))
  default     = []
  description = <<-EOT
    List of Fluent Bit OUTPUT sections. The trailing underscore keeps
    the name apart from Terraform's own outputs. Each entry defines a
    destination (e.g., cloudwatch_logs, s3, stdout). The name
    attribute specifies the plugin. Use match or match_regex to
    select which records to send; match_regex wins when both are set.
    Fluent Bit retries once and then drops the records; retry_limit
    changes that to a number, no_limits or no_retries.
    Use extra_properties for plugin-specific settings (e.g., region,
    log_group_name); it is an ordered list, and a key may repeat.
    Routes in inputs refer to an output by its alias.

    processors change the log records for this output only. They work
    like the processors in inputs, exist in YAML only, and make both
    classic outputs null.
  EOT

  validation {
    condition = alltrue([
      for s in var.outputs_ : s.alias == null ? true : can(regex("^\\S(.*\\S)?$", s.alias))
    ])
    error_message = "An alias must not be empty or have spaces around it: Fluent Bit doesn't start with an empty one, and a route doesn't find an output with spaces around its alias."
  }

  validation {
    condition = alltrue([
      for s in var.outputs_ : s.log_level == null ? true : contains(["off", "error", "warn", "info", "debug", "trace"], s.log_level)
    ])
    error_message = "log_level must be one of: off, error, warn, info, debug, trace."
  }

  validation {
    condition = alltrue([
      for s in var.outputs_ : s.retry_limit == null ? true : can(regex("^(0*[1-9][0-9]{0,8}|(?i:no_limits|no_retries|false|off)|\\$\\{[^{}]+\\})$", s.retry_limit))
    ])
    error_message = "retry_limit must be a whole number from 1, no_limits or no_retries. With a value it doesn't know, Fluent Bit drops the records after one retry."
  }

  validation {
    condition = alltrue(flatten([
      for s in var.outputs_ : [
        for p in s.extra_properties :
        can(regex("^[A-Za-z_][A-Za-z0-9_.-]*$", p.key)) && trimspace(p.value) != ""
      ]
    ]))
    error_message = "Each extra_properties entry needs a key of letters, digits, '_', '.' or '-', and a non-empty value."
  }

  validation {
    condition = alltrue([
      for s in var.outputs_ : length(setintersection(
        [for p in s.extra_properties : lower(p.key)],
        ["name", "match", "match_regex", "alias", "log_level", "retry_limit", "workers", "processors"]
      )) == 0
    ])
    error_message = "extra_properties must not repeat a setting that has its own attribute: name, match, match_regex, alias, log_level, retry_limit, workers, processors."
  }

  validation {
    condition = alltrue([
      for s in var.outputs_ : length([
        for i, p in s.extra_properties : p
        if i == 0 ? true : lower(p.key) != lower(s.extra_properties[i - 1].key)
      ]) == length(distinct([for p in s.extra_properties : lower(p.key)]))
    ])
    error_message = "Entries with the same key must follow each other in extra_properties: YAML renders them as one list. Use two sections when the order in between matters."
  }

  validation {
    condition = alltrue(flatten([
      for p in flatten(var.outputs_[*].processors) : [
        for e in p.extra_properties :
        can(regex("^[A-Za-z_][A-Za-z0-9_.-]*$", e.key)) && trimspace(e.value) != ""
      ]
    ]))
    error_message = "Each extra_properties entry of a processor needs a key of letters, digits, '_', '.' or '-', and a non-empty value."
  }

  validation {
    condition     = alltrue([for p in flatten(var.outputs_[*].processors) : trimspace(p.name) != ""])
    error_message = "A processor needs a name: Fluent Bit doesn't start with an empty one."
  }

  validation {
    condition = alltrue([
      for p in flatten(var.outputs_[*].processors) :
      length(setintersection([for e in p.extra_properties : lower(e.key)], ["name", "condition"])) == 0
    ])
    error_message = "extra_properties of a processor must not repeat a setting that has its own attribute: name, condition."
  }

  validation {
    condition = alltrue([
      for p in flatten(var.outputs_[*].processors) : length([
        for i, e in p.extra_properties : e
        if i == 0 ? true : lower(e.key) != lower(p.extra_properties[i - 1].key)
      ]) == length(distinct([for e in p.extra_properties : lower(e.key)]))
    ])
    error_message = "Entries with the same key must follow each other in extra_properties of a processor: YAML renders them as one list. Use two processors when the order in between matters."
  }

  validation {
    condition = alltrue([
      for p in flatten(var.outputs_[*].processors) : p.condition == null || p.name == "content_modifier"
    ])
    error_message = "Only the processor content_modifier takes a condition. Fluent Bit 4.2 ignores the condition of a filter that is used as a processor, and changes every record."
  }

  validation {
    condition = alltrue([
      for c in flatten([
        for s in var.outputs_ : [
          for c in s.processors[*].condition : c if c != null
        ]
      ]) : contains(["and", "or"], c.op) && length(c.rules) > 0
    ])
    error_message = "A condition needs at least one rule, and its op must be \"and\" or \"or\"."
  }

  validation {
    condition = alltrue([
      for r in flatten([
        for s in var.outputs_ : [
          for c in s.processors[*].condition : c.rules if c != null
        ]
        ]) : (
        contains(["eq", "neq", "gt", "gte", "lt", "lte", "regex", "not_regex", "in", "not_in"], r.op)
      )
    ])
    error_message = "The op of a rule must be one of: eq, neq, gt, gte, lt, lte, regex, not_regex, in, not_in. With another op, a route never matches."
  }

  validation {
    condition = alltrue([
      for r in flatten([
        for s in var.outputs_ : [
          for c in s.processors[*].condition : c.rules if c != null
        ]
        ]) : (
        startswith(r.field, "$")
      )
    ])
    error_message = "The field of a rule must start with $, for example \"$level\". Without it, the rule never matches."
  }

  validation {
    condition = alltrue([
      for r in flatten([
        for s in var.outputs_ : [
          for c in s.processors[*].condition : c.rules if c != null
        ]
        ]) : (
        contains(["in", "not_in"], r.op)
        ? r.value == null && length(r.values == null ? [] : r.values) > 0 && alltrue([for v in r.values == null ? [] : r.values : v != null])
        : r.value != null && r.values == null
      )
    ])
    error_message = "A rule with op in or not_in needs values (a list, without null) and no value; every other op needs value and no values."
  }

  validation {
    condition = alltrue([
      for r in flatten([
        for s in var.outputs_ : [
          for c in s.processors[*].condition : c.rules if c != null
        ]
        ]) : (
        contains(["gt", "gte", "lt", "lte"], r.op) && r.value != null
        ? can(regex("^-?[0-9]+(\\.[0-9]+)?$", r.value))
        : true
      )
    ])
    error_message = "A rule with op gt, gte, lt or lte needs a number as its value."
  }

  validation {
    condition = alltrue([
      for r in flatten([
        for s in var.outputs_ : [
          for c in s.processors[*].condition : c.rules if c != null
        ]
        ]) : (
        contains(["regex", "not_regex"], r.op)
        ? true
        : !anytrue([for v in concat([r.value], r.values == null ? [] : r.values) : can(regex("\\$\\{", v))])
      )
    ])
    error_message = "Fluent Bit does not replace $${VAR} in the value of a rule, so the rule never matches. Pass the value from Terraform instead."
  }
}

variable "parsers" {
  type = list(object({
    name        = string
    format      = string
    regex       = optional(string)
    time_key    = optional(string)
    time_format = optional(string)
    time_keep   = optional(bool)
    time_offset = optional(string)
    types       = optional(string)
    extra_properties = optional(list(object({
      key   = string
      value = string
    })), [])
  }))
  default     = []
  description = <<-EOT
    List of Fluent Bit PARSER sections. Each entry defines a log
    parser. The format attribute must be one of: json, regex,
    ltsv, logfmt. When format is "regex", the regex attribute is
    required. Use extra_properties for less common settings like
    Decode_Field, Skip_Empty_Values, etc.; it is an ordered list, and
    a key may repeat.
  EOT

  validation {
    condition = alltrue([
      for p in var.parsers :
      contains(["json", "regex", "ltsv", "logfmt"], p.format)
    ])
    error_message = "Parser format must be one of: json, regex, ltsv, logfmt."
  }

  validation {
    condition     = alltrue([for p in var.parsers : p.format != "regex" || p.regex != null])
    error_message = "A parser with format \"regex\" needs the regex attribute."
  }

  validation {
    condition     = length(distinct([for p in var.parsers : trimspace(p.name)])) == length(var.parsers)
    error_message = "Each parser needs a name of its own: Fluent Bit doesn't start when two parsers have the same name."
  }

  validation {
    condition = alltrue([
      for p in var.parsers : p.time_offset == null ? true : can(regex("^([+-][01][0-9]:?[0-5][0-9]|Z)$", p.time_offset))
    ])
    error_message = "time_offset must be hours and minutes, such as +0200 or -05:30, or Z."
  }

  validation {
    condition = alltrue(flatten([
      for s in var.parsers : [
        for p in s.extra_properties :
        can(regex("^[A-Za-z_][A-Za-z0-9_.-]*$", p.key)) && trimspace(p.value) != ""
      ]
    ]))
    error_message = "Each extra_properties entry needs a key of letters, digits, '_', '.' or '-', and a non-empty value."
  }

  validation {
    condition = alltrue([
      for s in var.parsers : length(setintersection(
        [for p in s.extra_properties : lower(p.key)],
        ["name", "format", "regex", "time_key", "time_format", "time_keep", "time_offset", "types"]
      )) == 0
    ])
    error_message = "extra_properties must not repeat a setting that has its own attribute: name, format, regex, time_key, time_format, time_keep, time_offset, types."
  }
}

variable "multiline_parsers" {
  type = list(object({
    name          = string
    type          = string
    match_string  = optional(string)
    parser        = optional(string)
    key_content   = optional(string)
    flush_timeout = optional(string)
    rules = optional(list(object({
      state      = string
      regex      = string
      next_state = string
    })), [])
    extra_properties = optional(list(object({
      key   = string
      value = string
    })), [])
  }))
  default     = []
  description = <<-EOT
    List of Fluent Bit MULTILINE_PARSER sections. Each entry
    defines a multiline log parser with state machine rules. The
    type attribute must be one of: regex, endswith, equal (or eq).
    Type regex needs rules; the other types need match_string.
    The name must be unique, ignoring capitals, and not that of a
    built-in parser: docker, cri, go, java, python, ruby or json.
    Rules define state transitions: state is the current state
    name (first rule must use "start_state"), regex is the match
    pattern between slashes ("/^\\s+at /"), and next_state is the
    state of the rule that matches the lines that follow. A later rule
    can have several states: "cont1,cont2". Write the
    pattern as Fluent Bit should see it; the module does the quoting.
  EOT

  validation {
    condition = alltrue([
      for p in var.multiline_parsers :
      contains(["regex", "endswith", "equal", "eq"], p.type)
    ])
    error_message = "Multiline parser type must be one of: regex, endswith, equal, eq."
  }

  # The built-in parsers come first. Fluent Bit 4.2 doesn't have json yet.
  validation {
    condition = length(distinct(concat(
      ["docker", "cri", "go", "java", "python", "ruby", "json"],
      [for p in var.multiline_parsers : lower(trimspace(p.name))]
    ))) == 7 + length(var.multiline_parsers)
    error_message = "Each multiline parser needs a name of its own, not only different in capitals, and not docker, cri, go, java, python, ruby or json. Those are built in. Fluent Bit uses the first parser with the name and ignores yours without an error."
  }

  validation {
    condition = alltrue([
      for p in var.multiline_parsers :
      p.type == "regex" ? length(p.rules) > 0 : p.match_string != null && length(p.rules) == 0
    ])
    error_message = "A multiline parser of type \"regex\" needs rules; the other types need match_string and take no rules."
  }

  validation {
    condition = alltrue([
      for p in var.multiline_parsers : length(p.rules) == 0 ? true : p.rules[0].state == "start_state"
    ])
    error_message = "The first rule of a multiline parser must have state \"start_state\", without other states: in a list, Fluent Bit doesn't recognize it and never joins lines."
  }

  validation {
    condition = alltrue(flatten([
      for p in var.multiline_parsers : [
        for r in p.rules : contains(
          flatten([for s in p.rules : [for name in split(",", s.state) : trimspace(name)]]),
          r.next_state
        )
      ]
    ]))
    error_message = "Each next_state must be one state, of a rule in the same multiline parser."
  }

  validation {
    condition = alltrue([
      for r in flatten(var.multiline_parsers[*].rules) :
      r.state == "start_state" || alltrue([
        for name in split(",", r.state) : !contains(["", "start_state"], trimspace(name))
      ])
    ])
    error_message = "A list of states in a multiline rule can't have an empty state, which stops Fluent Bit, or \"start_state\", which makes it never join lines."
  }

  validation {
    condition     = alltrue([for r in flatten(var.multiline_parsers[*].rules) : can(regex("(?s)^/.+/[imx]*$", r.regex))])
    error_message = "The regex of a multiline rule must be a pattern between slashes, such as \"/^\\\\s+at /\", with only the options i, m and x after it. Otherwise Fluent Bit can join every line, or none, without an error."
  }

  validation {
    condition = alltrue(flatten([
      for s in var.multiline_parsers : [
        for p in s.extra_properties :
        can(regex("^[A-Za-z_][A-Za-z0-9_.-]*$", p.key)) && trimspace(p.value) != ""
      ]
    ]))
    error_message = "Each extra_properties entry needs a key of letters, digits, '_', '.' or '-', and a non-empty value."
  }

  validation {
    condition = alltrue([
      for s in var.multiline_parsers : length(setintersection(
        [for p in s.extra_properties : lower(p.key)],
        ["name", "type", "match_string", "parser", "key_content", "flush_timeout", "rule", "rules"]
      )) == 0
    ])
    error_message = "extra_properties must not repeat a setting that has its own attribute: name, type, match_string, parser, key_content, flush_timeout, rules."
  }
}
