# ECS with FireLens

The warnings about Fluent Bit were tested in 4.2.2 and 5.2.1. What it says about AWS comes from AWS's documentation, except
where it says "(tested)".

- [How it works](#how-it-works) · [Complete example](#complete-example) · [Permissions](#permissions) · [Variables and secrets](#variables-and-secrets)
- [What goes wrong](#what-goes-wrong) · [Without FireLens](#without-firelens) · [Other places](#other-places)

## How it works

The application's container has the log driver `awsfirelens`. ECS sends its output to a container with Fluent Bit in the
same task, and **writes the configuration for it: the input, and one output for each container** from the
`options` of its log driver. You only add filters and parsers.

The image `public.ecr.aws/aws-observability/aws-for-fluent-bit:init-3.6.0` contains Fluent Bit 5.2.1, and the older `init-3.2.0` contains 4.2.2.
The word `init` matters: that image
downloads your files from S3 when it starts, from the environment variables `aws_fluent_bit_init_s3_1`, `_2` and so
on. [Image](https://docs.fluentbit.io/manual/installation/downloads/aws-container)

- **It can't load YAML** (tested). So use `classic_config` and `classic_parsers_config`, without `processors` and `routes`.
- The tag of each record is `<container>-firelens-<task id>`. For a container `app`, use `match = "app-firelens-*"`.
- Each record has the text in `log`, and also `container_id`, `container_name` and `source`. With `enable-ecs-log-metadata`
  also `ecs_cluster`, `ecs_task_arn` and `ecs_task_definition`.
- An output can be in the `options` of the log driver, or in `outputs_`. **Not both for the same destination**, or everything arrives twice.

## Complete example

The filters and parsers:

```hcl
module "fluent_bit" {
  source  = "registry.connectstudios.com/luscii/config-renderer/fluentbit"
  version = "1.0.0"

  filters = [
    {
      name  = "parser"
      match = "app-firelens-*"
      extra_properties = [
        { key = "key_name", value = "log" },
        { key = "parser", value = "app_json" },
        { key = "reserve_data", value = "true" },
      ]
    },
    {
      name  = "grep"
      match = "app-firelens-*"
      extra_properties = [
        { key = "exclude", value = "level ^debug$" },
      ]
    },
  ]

  parsers = [
    {
      name        = "app_json"
      format      = "json"
      time_key    = "time"
      time_format = "%Y-%m-%dT%H:%M:%S.%L%z"
    },
  ]
}
```

The files, and the containers in the task definition:

```hcl other
resource "aws_s3_object" "parsers" {
  bucket  = var.config_bucket_name
  key     = "orders/parsers.conf"
  content = module.fluent_bit.classic_parsers_config
}

resource "aws_s3_object" "filters" {
  bucket  = var.config_bucket_name
  key     = "orders/filters.conf"
  content = module.fluent_bit.classic_config
}

resource "aws_ecs_task_definition" "this" {
  family                   = "orders"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 512
  memory                   = 1024
  execution_role_arn       = var.execution_role_arn
  task_role_arn            = aws_iam_role.task.arn

  container_definitions = jsonencode([
    {
      name              = "log-router"
      image             = "public.ecr.aws/aws-observability/aws-for-fluent-bit:init-3.6.0"
      essential         = true
      user              = "0"
      memoryReservation = 100
      firelensConfiguration = {
        type    = "fluentbit"
        options = { enable-ecs-log-metadata = "true" }
      }
      environment = [
        { name = "aws_fluent_bit_init_s3_1", value = "arn:aws:s3:::${var.config_bucket_name}/${aws_s3_object.parsers.key}" },
        { name = "aws_fluent_bit_init_s3_2", value = "arn:aws:s3:::${var.config_bucket_name}/${aws_s3_object.filters.key}" },
        { name = "CONFIG_HASH", value = sha256("${module.fluent_bit.classic_config}${module.fluent_bit.classic_parsers_config}") },
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.this.name
          awslogs-region        = "eu-west-1"
          awslogs-stream-prefix = "log-router"
        }
      }
    },
    {
      name      = "app"
      image     = var.app_image
      essential = true
      dependsOn = [{ containerName = "log-router", condition = "START" }]
      logConfiguration = {
        logDriver = "awsfirelens"
        options = {
          Name              = "cloudwatch_logs"
          region            = "eu-west-1"
          log_group_name    = aws_cloudwatch_log_group.this.name
          log_stream_prefix = "app/"
          retry_limit       = "10"
        }
      }
    },
  ])
}
```

- **`CONFIG_HASH` makes sure that a change is used.** The files are only read when a task starts. Without this variable, the task
  definition stays the same, and running tasks keep the old configuration.
- **A rollback to an older revision loads the newest files**, because their names don't change. To get the old filters back, apply the
  older Terraform code. Don't put a hash in the names: Terraform then deletes the old files, and older revisions can't start.
- **The log of Fluent Bit itself goes through `awslogs`.** Otherwise you can't see why it doesn't start.
- `dependsOn` starts Fluent Bit first and stops it last.
- The repository of the module has this as a full example, `examples/ecs-firelens`.

## Permissions

[How Fluent Bit finds credentials](https://docs.fluentbit.io/manual/administration/aws-credentials): first environment variables, then files, and on ECS the
**task role**.

| Role | Needs |
|---|---|
| Task role | `s3:GetObject` on both files, `s3:GetBucketLocation` on the bucket, and what [the output](outputs.md) needs. `kms:Decrypt` if the bucket has its own key |
| Execution role | Pulling images, the `awslogs` log group, and reading the secrets from `secrets` and `secretOptions` |

- **`AccessDenied` with the right policy** nearly always means that it is on the execution role.
- `AWS_ACCESS_KEY_ID` in the container wins from the task role. Don't set it.

## Variables and secrets

In a value, `$${NAME}` becomes the environment variable, when Fluent Bit starts. In Terraform, write two dollar signs:

```hcl
outputs_ = [
  {
    name  = "datadog"
    match = "app-firelens-*"
    extra_properties = [
      { key = "host", value = "http-intake.logs.datadoghq.eu" },
      { key = "tls", value = "on" },
      { key = "apikey", value = "$${DD_API_KEY}" },
    ]
  },
]
```

Give the Fluent Bit container that variable from Secrets Manager:

```hcl other
secrets = [
  { name = "DD_API_KEY", valueFrom = aws_secretsmanager_secret.datadog.arn },
]
```

If the output is in the log driver's `options`, use `secretOptions` there: `{ name = "apikey", valueFrom = … }`.

- **A variable that isn't set becomes empty**, with one warning. The output then starts with an empty password.
- A default, `$${NAME:-value}`, only works from 5.0.6 (docs).
- The section `env` of YAML can't be made with the module. Use the container's environment.
- More: [in YAML](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/yaml/environment-variables-section),
  [in classic](https://docs.fluentbit.io/manual/administration/configuring-fluent-bit/classic-mode/variables).

## What goes wrong

- **`match` doesn't fit.** `match = "app"` or `app.*` fits nothing. Filters then do nothing, and outputs lose everything.
- **A line over 16 KB arrives in parts.** The record has `partial_message`. Join them with the [`multiline`](filters.md#multiline) filter, with
  `mode` as `partial_message`, as the first filter.
- **Stack traces arrive line by line.** Use the same filter, with `multiline.parser`.
- **Records lose `container_name` and `ecs_cluster`.** The `parser` filter needs `reserve_data`.
- **When Fluent Bit stops, the task stops**, if it is `essential`. That is right: otherwise the application runs on without logs.
- **A file can't be read from S3, and the exit code is still 0** (tested). The log router stops, so no unfiltered line gets through. If it's
  `essential`, the task stops too; if not, the application runs on without logs. It looks like a normal stop, and an alarm on exit codes
  misses it. Only the log router's own log says why. Keep that log with `awslogs`, and set an alarm on it with the CloudWatch filter pattern
  `"level=fatal" "FluentBit Init Process"`. With only `level=fatal`, lines of the application in the same log group fit too.
- **Fluent Bit is killed for memory.** Raise `memoryReservation` of the log router. ECS makes the input itself, and since agent 1.89.0 with a
  `mem_buf_limit` of half that number (25 MB without a reservation or `memory`; from the agent's source). Older agents set no limit. An input that you
  add needs its own `mem_buf_limit`.
- **Records are missing when the destination is slow.** At that limit the input pauses, and records wait in Docker, outside Fluent Bit. Only that
  second buffer is what `log-driver-buffer-limit` sets, in the `options` of the application's log driver, as a number of records (docs). Above it,
  records are lost.
- **The last records are missing after a deployment.** Raise `grace` in `service` and `stopTimeout` of the container: see
  [delivery.md](delivery.md#stopping).

## Without FireLens

An application that writes to files can share a volume with Fluent Bit. Then you do need `inputs` (`tail`) and `outputs_`. With your own
image or start command, you can load `yaml_config`, and use processors and routes:

```hcl other
resource "aws_ssm_parameter" "fluent_bit" {
  name  = "/orders/fluent-bit"
  type  = "String"
  tier  = "Advanced"
  value = module.fluent_bit.yaml_config
}
```

A parameter has at most 8 KB. The container gets it through `secrets`, and writes it to a file ending in `.yaml` before it starts Fluent Bit. The
image needs a shell for that, which `fluent/fluent-bit` doesn't have.

## Other places

- **[Docker](https://docs.fluentbit.io/manual/installation/downloads/docker):** mount the file, and start with `-c /fluent-bit/etc/fluent-bit.yaml`.
- **[Kubernetes](https://docs.fluentbit.io/manual/installation/downloads/kubernetes):** put `yaml_config` in a ConfigMap. Fluent Bit's own Helm chart also
  installs what the `kubernetes` filter needs.
