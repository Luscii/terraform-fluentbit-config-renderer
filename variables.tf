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
  }))
  default     = []
  description = <<-EOT
    List of Fluent Bit INPUT sections. Each entry defines a data
    source (e.g., tail, forward, syslog). The name attribute
    specifies the plugin. Use extra_properties for plugin-specific
    settings (e.g., Path for tail, Port for forward); it is an
    ordered list, and a key may repeat.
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
        ["name", "tag", "alias", "log_level", "mem_buf_limit", "storage.type", "routable", "threaded"]
      )) == 0
    ])
    error_message = "extra_properties must not repeat a setting that has its own attribute: name, tag, alias, log_level, mem_buf_limit, storage_type, routable, threaded."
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
  EOT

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
        ["name", "match", "match_regex", "alias", "log_level", "retry_limit", "workers"]
      )) == 0
    ])
    error_message = "extra_properties must not repeat a setting that has its own attribute: name, match, match_regex, alias, log_level, retry_limit, workers."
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
