locals {
  # ── Normalization: typed attributes → canonical [key, value] tuples ──

  service_sections = var.service != null ? [{
    type = "SERVICE"
    properties = concat(
      var.service.flush != null ? [["Flush", var.service.flush]] : [],
      var.service.grace != null ? [["Grace", tostring(var.service.grace)]] : [],
      var.service.log_level != null ? [["Log_Level", var.service.log_level]] : [],
      var.service.log_file != null ? [["Log_File", var.service.log_file]] : [],
      var.service.http_server != null ? [["HTTP_Server", var.service.http_server]] : [],
      var.service.http_listen != null ? [["HTTP_Listen", var.service.http_listen]] : [],
      var.service.http_port != null ? [["HTTP_Port", tostring(var.service.http_port)]] : [],
      var.service.parsers_file != null ? [["Parsers_File", var.service.parsers_file]] : [],
      var.service.storage_path != null ? [["storage.path", var.service.storage_path]] : [],
      [for p in var.service.extra_properties : [p.key, p.value]],
    )
  }] : []

  input_sections = [
    for input in var.inputs : {
      type = "INPUT"
      properties = concat(
        [["Name", input.name]],
        input.tag != null ? [["Tag", input.tag]] : [],
        input.alias != null ? [["Alias", input.alias]] : [],
        input.log_level != null ? [["Log_Level", input.log_level]] : [],
        input.mem_buf_limit != null ? [["Mem_Buf_Limit", input.mem_buf_limit]] : [],
        input.storage_type != null ? [["storage.type", input.storage_type]] : [],
        input.routable != null ? [["Routable", input.routable ? "On" : "Off"]] : [],
        input.threaded != null ? [["Threaded", input.threaded ? "On" : "Off"]] : [],
        [for p in input.extra_properties : [p.key, p.value]],
      )
      processors = input.processors
      routes     = input.routes
    }
  ]

  filter_sections = [
    for filter in var.filters : {
      type = "FILTER"
      properties = concat(
        [["Name", filter.name]],
        filter.match_regex != null ? [["Match_Regex", filter.match_regex]] : (
          filter.match != null ? [["Match", filter.match]] : []
        ),
        filter.alias != null ? [["Alias", filter.alias]] : [],
        filter.log_level != null ? [["Log_Level", filter.log_level]] : [],
        [for p in filter.extra_properties : [p.key, p.value]],
      )
    }
  ]

  output_sections = [
    for output in var.outputs_ : {
      type = "OUTPUT"
      properties = concat(
        [["Name", output.name]],
        output.match_regex != null ? [["Match_Regex", output.match_regex]] : (
          output.match != null ? [["Match", output.match]] : []
        ),
        output.alias != null ? [["Alias", output.alias]] : [],
        output.log_level != null ? [["Log_Level", output.log_level]] : [],
        output.retry_limit != null ? [["Retry_Limit", output.retry_limit]] : [],
        output.workers != null ? [["Workers", tostring(output.workers)]] : [],
        [for p in output.extra_properties : [p.key, p.value]],
      )
      processors = output.processors
    }
  ]

  parser_sections = [
    for parser in var.parsers : {
      type = "PARSER"
      properties = concat(
        [["Name", parser.name]],
        [["Format", parser.format]],
        parser.regex != null ? [["Regex", parser.regex]] : [],
        parser.time_key != null ? [["Time_Key", parser.time_key]] : [],
        parser.time_format != null ? [["Time_Format", parser.time_format]] : [],
        parser.time_keep != null ? [["Time_Keep", parser.time_keep ? "On" : "Off"]] : [],
        parser.time_offset != null ? [["Time_Offset", parser.time_offset]] : [],
        parser.types != null ? [["Types", parser.types]] : [],
        [for p in parser.extra_properties : [p.key, p.value]],
      )
    }
  ]

  multiline_parser_sections = [
    for mp in var.multiline_parsers : {
      type  = "MULTILINE_PARSER"
      rules = mp.rules
      properties = concat(
        [["Name", mp.name]],
        [["Type", mp.type]],
        mp.match_string != null ? [["match_string", mp.match_string]] : [],
        mp.parser != null ? [["parser", mp.parser]] : [],
        mp.key_content != null ? [["key_content", mp.key_content]] : [],
        mp.flush_timeout != null ? [["flush_timeout", mp.flush_timeout]] : [],
        [for p in mp.extra_properties : [p.key, p.value]],
      )
    }
  ]

  # ── Canonical sections: single ordered list ──
  # Both formats render from this list. Rules stay structured, because each
  # format writes them differently. Processors and routes are YAML only.

  sections = [
    for s in concat(
      local.service_sections,
      local.input_sections,
      local.filter_sections,
      local.output_sections,
      local.parser_sections,
      local.multiline_parser_sections,
      ) : {
      type       = s.type
      properties = s.properties
      rules      = try(s.rules, [])
      processors = try(s.processors, [])
      routes     = try(s.routes, [])
    }
  ]

  uses_yaml_only_features = anytrue([for s in local.sections : length(s.processors) + length(s.routes) > 0])

  # ── Classic format ──
  # PARSER and MULTILINE_PARSER are only allowed in a separate parsers file,
  # so they get their own output.

  classic_sections = [
    for s in local.sections : {
      type = s.type
      properties = concat(s.properties, [
        # Every rule field is quoted, otherwise a space in the pattern splits
        # it. Inside quotes only \" is special; backslashes stay as they are.
        for r in s.rules : ["rule", join(" ", [
          for field in [r.state, r.regex, r.next_state] :
          "\"${replace(field, "\"", "\\\"")}\""
        ])]
      ])
      key_width = max(concat([for p in s.properties : length(p[0])], [length(s.rules) > 0 ? 4 : 0])...)
    }
  ]

  classic_config = templatefile("${path.module}/templates/classic.tftpl", {
    sections = [for s in local.classic_sections : s if !endswith(s.type, "PARSER")]
  })

  classic_parsers_config = templatefile("${path.module}/templates/classic.tftpl", {
    sections = [for s in local.classic_sections : s if endswith(s.type, "PARSER")]
  })

  # ── YAML format ──
  # Rendered line by line instead of with yamlencode(), which sorts keys: some
  # plugins (e.g. modify) apply their properties in the order they are written.

  yaml_sections = [
    for s in local.sections : {
      type = s.type
      lines = concat(
        # Outside the pipeline, Fluent Bit rejects a list but accepts the same
        # key twice. Strict YAML parsers such as yamldecode() do not.
        [for p in s.properties : "${p[0]}: ${trimspace(yamlencode(p[1]))}" if !contains(["INPUT", "FILTER", "OUTPUT"], s.type)],
        [
          # In the pipeline, a repeated key becomes one key with a list.
          for key in distinct([for p in s.properties : lower(p[0])]) :
          format(
            length([for p in s.properties : p if lower(p[0]) == key]) == 1 ? "%s: %s" : "%s: [%s]",
            [for p in s.properties : p[0] if lower(p[0]) == key][0],
            join(", ", [for p in s.properties : trimspace(yamlencode(p[1])) if lower(p[0]) == key])
          )
          if contains(["INPUT", "FILTER", "OUTPUT"], s.type)
        ],
        length(s.rules) > 0 ? ["rules:"] : [],
        flatten([
          for r in s.rules : [
            "  - state: ${trimspace(yamlencode(r.state))}",
            "    regex: ${trimspace(yamlencode(r.regex))}",
            "    next_state: ${trimspace(yamlencode(r.next_state))}",
          ]
        ]),
        # JSON is valid YAML. It keeps a value with line breaks, such as Lua
        # code, on one line; yamlencode() would not.
        length(s.processors) > 0 ? ["processors:", "  logs:"] : [],
        flatten([
          for p in s.processors : [
            for i, line in concat(
              ["name: ${jsonencode(p.name)}"],
              [
                for key in distinct([for e in p.extra_properties : lower(e.key)]) :
                format(
                  length([for e in p.extra_properties : e if lower(e.key) == key]) == 1 ? "%s: %s" : "%s: [%s]",
                  [for e in p.extra_properties : e.key if lower(e.key) == key][0],
                  join(", ", [for e in p.extra_properties : jsonencode(e.value) if lower(e.key) == key])
                )
              ],
              p.condition == null ? [] : [
                format("condition: {\"op\":%s,\"rules\":[%s]}", jsonencode(p.condition.op), join(",", [
                  for r in p.condition.rules :
                  # Here Fluent Bit compares with 0, unless the number has a
                  # decimal point and no quotes. jsonencode() would write 500.0
                  # as 500. In a route, text works.
                  contains(["gt", "gte", "lt", "lte"], r.op)
                  ? format(
                    "{\"field\":%s,\"op\":%s,\"value\":%s}",
                    jsonencode(r.field), jsonencode(r.op), length(regexall("\\.", r.value)) > 0 ? r.value : "${r.value}.0"
                  )
                  : jsonencode({ field = r.field, op = r.op, value = one([for v in [r.value, r.values] : v if v != null]) })
                ]))
              ]
            ) : "${i == 0 ? "    - " : "      "}${line}"
          ]
        ]),
        length(s.routes) > 0 ? ["routes:", "  logs:"] : [],
        flatten([
          for route in s.routes : [
            "    - name: ${jsonencode(route.name)}",
            format("      condition: %s", !route.default ? jsonencode({
              op = route.condition.op
              rules = [
                for r in route.condition.rules :
                { field = r.field, op = r.op, value = one([for v in [r.value, r.values] : v if v != null]) }
              ]
            }) : jsonencode({ default = true })),
            "      to: ${jsonencode({ outputs = route.outputs })}",
          ]
        ])
      )
    }
  ]

  yaml_config = templatefile("${path.module}/templates/yaml.tftpl", {
    service = flatten([for s in local.yaml_sections : s.lines if s.type == "SERVICE"])
    definitions = {
      parsers           = [for s in local.yaml_sections : s.lines if s.type == "PARSER"]
      multiline_parsers = [for s in local.yaml_sections : s.lines if s.type == "MULTILINE_PARSER"]
    }
    pipeline = {
      inputs  = [for s in local.yaml_sections : s.lines if s.type == "INPUT"]
      filters = [for s in local.yaml_sections : s.lines if s.type == "FILTER"]
      outputs = [for s in local.yaml_sections : s.lines if s.type == "OUTPUT"]
    }
  })
}
