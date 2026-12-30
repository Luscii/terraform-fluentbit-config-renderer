# On ECS, FireLens generates the inputs and outputs, so this only renders the
# filters and parsers. The AWS init image downloads both files from S3 when the
# task starts and adds them to the FireLens configuration.
module "fluent_bit" {
  source = "../../"

  filters = [
    # Try each parser in turn; the first one that matches wins.
    {
      name = "parser"
      extra_properties = [
        { key = "Key_Name", value = "log" },
        { key = "Parser", value = "app_json" },
        { key = "Parser", value = "app_text" },
        { key = "Reserve_Data", value = "On" },
      ]
    },
    {
      name = "grep"
      extra_properties = [
        { key = "Exclude", value = "path ^/health" },
        { key = "Exclude", value = "level ^debug$" },
      ]
    }
  ]

  parsers = [
    {
      name        = "app_json"
      format      = "json"
      time_key    = "datetime"
      time_format = "%Y-%m-%dT%H:%M:%S%z"
      time_keep   = false
    },
    {
      name   = "app_text"
      format = "regex"
      regex  = "^(?<level>\\w+): (?<message>.*)$"
    }
  ]
}

data "aws_region" "current" {}

# Classic format: the init image cannot load YAML files.
resource "aws_s3_object" "filters" {
  bucket  = var.config_bucket_name
  key     = "${var.name}/filters.conf"
  content = module.fluent_bit.classic_config
}

resource "aws_s3_object" "parsers" {
  bucket  = var.config_bucket_name
  key     = "${var.name}/parsers.conf"
  content = module.fluent_bit.classic_parsers_config
}

resource "aws_cloudwatch_log_group" "this" {
  # checkov:skip=CKV_AWS_158:Example without a customer managed KMS key
  # checkov:skip=CKV_AWS_338:Example logs do not need a year of retention
  name              = "/ecs/${var.name}"
  retention_in_days = 30
}

resource "aws_iam_role" "task" {
  name = "${var.name}-task"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "fluent_bit" {
  name = "fluent-bit"
  role = aws_iam_role.task.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadConfiguration"
        Effect = "Allow"
        Action = "s3:GetObject"
        Resource = [
          "arn:aws:s3:::${var.config_bucket_name}/${var.name}/filters.conf",
          "arn:aws:s3:::${var.config_bucket_name}/${var.name}/parsers.conf",
        ]
      },
      {
        Sid      = "FindBucketRegion"
        Effect   = "Allow"
        Action   = "s3:GetBucketLocation"
        Resource = "arn:aws:s3:::${var.config_bucket_name}"
      },
      {
        Sid      = "WriteLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.this.arn}:*"
      },
    ]
  })
}

resource "aws_ecs_task_definition" "this" {
  family                   = var.name
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 512
  execution_role_arn       = var.execution_role_arn
  task_role_arn            = aws_iam_role.task.arn

  container_definitions = jsonencode([
    {
      name      = "log-router"
      image     = "public.ecr.aws/aws-observability/aws-for-fluent-bit:init-3.2.0"
      essential = true
      user      = "0"
      firelensConfiguration = {
        type    = "fluentbit"
        options = { enable-ecs-log-metadata = "true" }
      }
      environment = [
        { name = "aws_fluent_bit_init_s3_1", value = "arn:aws:s3:::${var.config_bucket_name}/${aws_s3_object.parsers.key}" },
        { name = "aws_fluent_bit_init_s3_2", value = "arn:aws:s3:::${var.config_bucket_name}/${aws_s3_object.filters.key}" },
        # The files are only read at startup. This makes a changed configuration
        # a new task definition revision, so a deployment picks it up.
        {
          name  = "FLUENT_BIT_CONFIG_HASH"
          value = sha256("${module.fluent_bit.classic_config}${module.fluent_bit.classic_parsers_config}")
        },
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.this.name
          awslogs-region        = data.aws_region.current.region
          awslogs-stream-prefix = "log-router"
        }
      }
    },
    {
      name      = "app"
      image     = "public.ecr.aws/docker/library/busybox:1.37"
      essential = true
      command   = ["sh", "-c", "while true; do echo 'info: hello'; echo 'debug: dropped'; sleep 10; done"]
      dependsOn = [{ containerName = "log-router", condition = "START" }]
      logConfiguration = {
        logDriver = "awsfirelens"
        options = {
          Name              = "cloudwatch_logs"
          region            = data.aws_region.current.region
          log_group_name    = aws_cloudwatch_log_group.this.name
          log_stream_prefix = "app/"
        }
      }
    },
  ])
}
