# Every typed service, input, filter and output attribute is accepted.
service = {
  flush        = "1"
  grace        = 2
  log_level    = "info"
  log_file     = "/dev/stderr"
  http_server  = "On"
  http_listen  = "0.0.0.0"
  http_port    = 2021
  storage_path = "/tmp/fluent-bit-storage"
  extra_properties = [
    { key = "storage.sync", value = "normal" },
  ]
}

inputs = [
  {
    name          = "tail"
    tag           = "app"
    alias         = "in_app"
    log_level     = "info"
    mem_buf_limit = "5MB"
    storage_type  = "filesystem"
    routable      = true
    threaded      = true
    extra_properties = [
      { key = "Path", value = "/case/input.log" },
      { key = "Read_from_Head", value = "On" },
    ]
  }
]

filters = [
  {
    name      = "modify"
    match     = "app"
    alias     = "add_team"
    log_level = "warn"
    extra_properties = [
      { key = "Add", value = "team platform" },
    ]
  }
]

outputs_ = [
  {
    name        = "stdout"
    match       = "app"
    alias       = "out_stdout"
    log_level   = "info"
    retry_limit = "3"
    workers     = 1
    extra_properties = [
      { key = "Format", value = "json_lines" },
    ]
  }
]
