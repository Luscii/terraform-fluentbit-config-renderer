output "task_definition_arn" {
  value       = aws_ecs_task_definition.this.arn
  description = "ARN of the task definition to run or to use in an ECS service."
}

output "filters_config" {
  value       = module.fluent_bit.classic_config
  description = "Rendered filters, as uploaded to S3."
}

output "parsers_config" {
  value       = module.fluent_bit.classic_parsers_config
  description = "Rendered parsers, as uploaded to S3."
}
