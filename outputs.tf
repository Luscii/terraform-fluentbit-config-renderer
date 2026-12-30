output "classic_config" {
  value       = local.classic_config
  description = "Rendered Fluent Bit main configuration in classic INI-style format (SERVICE, INPUT, FILTER, OUTPUT sections)."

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
  value       = local.classic_parsers_config
  description = "Rendered Fluent Bit parsers configuration in classic INI-style format (PARSER, MULTILINE_PARSER sections). Save it as a separate file and load it with service.parsers_file or the -R flag; the AWS init image adds -R by itself. Without that, Fluent Bit does not know these parsers."
}

output "yaml_config" {
  value       = local.yaml_config
  description = "Rendered Fluent Bit configuration in YAML format (all sections in one file)."
}
