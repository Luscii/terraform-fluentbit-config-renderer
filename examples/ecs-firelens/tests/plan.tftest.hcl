# Checks the wiring without AWS credentials. That Fluent Bit starts with these
# files is tested by the ecs-firelens case in tests/runtime/.

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = { region = "eu-central-1" }
  }

  mock_resource "aws_cloudwatch_log_group" {
    defaults = { arn = "arn:aws:logs:eu-central-1:111122223333:log-group:/ecs/example" }
  }

  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::111122223333:role/example-task" }
  }
}

variables {
  name               = "example"
  config_bucket_name = "my-config-bucket"
  execution_role_arn = "arn:aws:iam::111122223333:role/example-execution"
}

run "log_router_loads_the_rendered_files" {
  assert {
    condition = {
      for e in jsondecode(aws_ecs_task_definition.this.container_definitions)[0].environment : e.name => e.value
      if startswith(e.name, "aws_fluent_bit_init_")
      } == {
      aws_fluent_bit_init_s3_1 = "arn:aws:s3:::my-config-bucket/example/parsers.conf"
      aws_fluent_bit_init_s3_2 = "arn:aws:s3:::my-config-bucket/example/filters.conf"
    }
    error_message = "The log router should load both files from S3, got: ${aws_ecs_task_definition.this.container_definitions}"
  }

  assert {
    condition     = strcontains(jsondecode(aws_ecs_task_definition.this.container_definitions)[0].image, ":init-")
    error_message = "Only the init image loads files from S3."
  }

  assert {
    condition     = startswith(aws_s3_object.filters.content, "[FILTER]") && startswith(aws_s3_object.parsers.content, "[PARSER]")
    error_message = "Filters and parsers should be separate files, got: ${aws_s3_object.filters.content}"
  }
}
