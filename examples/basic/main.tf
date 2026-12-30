module "example" {
  source = "../../"

  inputs = [
    {
      name = "tail"
      tag  = "app.logs"
      extra_properties = [
        { key = "Path", value = "/var/log/*.log" },
      ]
    }
  ]

  outputs_ = [
    {
      name  = "stdout"
      match = "*"
    }
  ]
}
