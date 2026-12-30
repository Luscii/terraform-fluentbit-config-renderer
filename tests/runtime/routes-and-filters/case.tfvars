# To a filter, the tag of a routed record is the name of its route. So `match`
# is "all" for a filter that has to change it, and one with "app" doesn't.
#
# rewrite_tag sends a copy with a new tag. That follows its tag, not the routes,
# so it reaches an output that no route names. It would also reach archive with
# the default match "*". What a route sends there doesn't depend on match.

service = {
  flush = "1"
}

inputs = [
  {
    name  = "tail"
    alias = "app"
    tag   = "app"
    extra_properties = [
      { key = "path", value = "/case/input.log" },
      { key = "read_from_head", value = "true" },
    ]
    routes = [
      { name = "all", default = true, outputs = ["archive"] },
    ]
  }
]

filters = [
  {
    name  = "modify"
    match = "all"
    extra_properties = [
      { key = "add", value = "by_route yes" },
    ]
  },
  {
    name  = "modify"
    match = "app"
    extra_properties = [
      { key = "add", value = "by_tag yes" },
    ]
  },
  {
    name  = "rewrite_tag"
    match = "all"
    extra_properties = [
      { key = "rule", value = "$log ^Error alerts true" },
    ]
  },
]

outputs_ = [
  {
    name  = "stdout"
    alias = "archive"
    match = "app"
    extra_properties = [
      { key = "format", value = "json_lines" },
    ]
    processors = [
      { name = "modify", extra_properties = [{ key = "add", value = "output archive" }] },
    ]
  },
  {
    name  = "stdout"
    match = "alerts"
    extra_properties = [
      { key = "format", value = "json_lines" },
    ]
    processors = [
      { name = "modify", extra_properties = [{ key = "add", value = "output alerts" }] },
    ]
  },
]
