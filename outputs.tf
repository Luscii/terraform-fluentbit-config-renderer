output "classic_config" {
  value       = local.uses_yaml_only_features ? null : local.classic_config
  description = "Rendered Fluent Bit main configuration in classic INI-style format (SERVICE, INPUT, FILTER, OUTPUT sections). Null when inputs or outputs_ use processors or routes, which classic format does not have."

  # Classic format has no way to continue a value on the next line, so a line
  # break would end the value and turn the rest into configuration.
  precondition {
    condition = !anytrue(flatten([
      for s in local.sections : [
        [for p in s.properties : can(regex("[\\r\\n]", p[1]))],
        [for r in s.rules : can(regex("[\\r\\n]", "${r.state}${r.regex}${r.next_state}"))],
      ]
    ]))
    error_message = "Values must not contain line breaks."
  }

  precondition {
    condition = !anytrue(flatten([
      for s in local.sections : [for p in s.properties : trimspace(p[1]) == ""]
    ]))
    # nonsensitive(), because Terraform hides a message that depends on a secret,
    # and try(), because it fails in older versions when there is no secret.
    error_message = "Fluent Bit doesn't load a configuration with an empty value. Give these a value, or leave them out: ${join(", ", distinct(flatten([
      for s in local.sections : [
        for p in s.properties : "${p[0]} in ${s.type}" if try(nonsensitive(trimspace(p[1]) == ""), trimspace(p[1]) == "")
      ]
    ])))}."
  }
}

output "classic_parsers_config" {
  value       = local.uses_yaml_only_features ? null : local.classic_parsers_config
  description = "Rendered Fluent Bit parsers configuration in classic INI-style format (PARSER, MULTILINE_PARSER sections). Save it as a separate file and load it with service.parsers_file or the -R flag; the AWS init image adds -R by itself. Without that, Fluent Bit does not know these parsers. Null when inputs or outputs_ use processors or routes, which classic format does not have."
}

output "yaml_config" {
  value       = local.yaml_config
  description = "Rendered Fluent Bit configuration in YAML format (all sections in one file), including processors and routes."

  # These look at two variables. A validation can only do that from Terraform
  # 1.9 on.
  precondition {
    condition = alltrue([
      for alias in flatten(flatten(var.inputs[*].routes)[*].outputs) :
      length([for o in var.outputs_ : o if o.alias == alias]) == 1
    ])
    error_message = "Exactly one output must have the alias that a route names. This is not so for: ${join(", ", distinct([
      for alias in flatten(flatten(var.inputs[*].routes)[*].outputs) :
      alias if length([for o in var.outputs_ : o if o.alias == alias]) != 1
    ]))}."
  }

  # Fluent Bit replaces the variable in the alias itself, but compares it with
  # the text in the routes.
  precondition {
    condition = length(flatten(var.inputs[*].routes)) == 0 || alltrue([
      for alias in concat(var.inputs[*].alias, var.outputs_[*].alias) : alias == null ? true : !can(regex("\\$\\{", alias))
    ])
    error_message = "When an input has routes, the alias of an input or output can't contain a $${VAR}: Fluent Bit then doesn't find it, and sends the records to the wrong output. Use the text itself, or let Terraform fill it in."
  }

  # Fluent Bit also finds an output by its plugin name, and by the name it
  # generates: <plugin>.<index>, counted over all outputs.
  precondition {
    condition = !anytrue(flatten([
      for alias in flatten(flatten(var.inputs[*].routes)[*].outputs) : [
        for i, o in var.outputs_ : contains([lower(o.name), "${lower(o.name)}.${i}"], alias) && o.alias != alias
      ]
    ]))
    error_message = "A route names an alias that is also the plugin name of another output, or the name that Fluent Bit generates for it (such as stdout.0), and Fluent Bit may send the records there. Give the output an alias that is neither."
  }

  # An output with its own match can get the records that a filter sends out
  # again, such as rewrite_tag. Those follow their tag, not the routes.
  precondition {
    condition = !alltrue([for i in var.inputs : length(i.routes) > 0]) || length(var.inputs) == 0 || alltrue([
      for o in var.outputs_ : o.match != "*" || o.match_regex != null || contains(flatten(flatten(var.inputs[*].routes)[*].outputs), o.alias == null ? "" : o.alias)
    ])
    error_message = "Every input has routes, so an output that no route names never gets a record of an input. Add its alias to a route, or remove the output. If it is for records that a filter such as rewrite_tag sends out again, set its match to their tag."
  }

  precondition {
    condition     = !(length(var.inputs) == 1 && length(var.outputs_) == 1 && length(flatten(var.inputs[*].routes)) > 0)
    error_message = "Fluent Bit 4.2 ignores routes when there is one input and one output, and sends every record to that output. Add an output with the plugin \"null\" and send the default route there."
  }
}
