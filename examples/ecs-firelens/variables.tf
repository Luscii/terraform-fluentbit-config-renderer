variable "name" {
  type        = string
  default     = "fluent-bit-example"
  description = "Name of the task definition, its role and its log group, and prefix of the configuration files in S3."
}

variable "config_bucket_name" {
  type        = string
  description = "Name of an existing S3 bucket for the Fluent Bit configuration. If it uses a customer managed KMS key, also give the task role kms:Decrypt on that key."
}

variable "execution_role_arn" {
  type        = string
  description = "ARN of an existing ECS task execution role, used to pull the images and to write the log router's own logs."
}
