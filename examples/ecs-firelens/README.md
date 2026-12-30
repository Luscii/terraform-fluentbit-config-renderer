# ECS with FireLens

A Fargate task with an app container and a Fluent Bit log router. The router parses the app's logs, drops health checks and debug lines, and sends the rest to CloudWatch Logs.

How it fits together:

1. FireLens generates the Fluent Bit input and output, from the app container's `logConfiguration`.
2. This module renders only the filters and parsers. Terraform uploads them to S3 as two files.
3. The log router uses the `init-` variant of the AWS image. At startup it downloads the files named in `aws_fluent_bit_init_s3_1` and `_2`, and adds them to the FireLens configuration.

Things to keep when you copy this:

- **The `init-` image.** The normal image ignores the `aws_fluent_bit_init_s3_*` variables, without an error.
- **Classic format.** The init image can't load YAML.
- **`FLUENT_BIT_CONFIG_HASH`.** The files are only read at startup. The hash changes the task definition when the configuration changes, so your next deployment picks it up.
- **The log router's own log**, in `awslogs`. If the init image can't read a file from S3, the log router stops with exit code 0. The task stops too, because the log router is `essential`. Only this log says why. Set an alarm on it, not on the exit code, with the CloudWatch filter pattern `"level=fatal" "FluentBit Init Process"`. The app's logs are in the same log group, and with only `level=fatal` they could set it off.

### Rolling back

The two S3 files always hold the newest configuration. A task from an older revision loads those too, for example when the deployment circuit breaker goes back to that revision. To get the old filters and parsers back, apply the older Terraform code.

Don't solve this with a hash in the file names. Terraform then deletes the old files, and a task from an older revision can't start, because the init image stops when it can't download a file. If every revision must keep its own configuration, upload the files outside this Terraform state, under a new name for each version, and keep them as long as you may need that revision.

## Usage

You need an S3 bucket and an ECS task execution role that can write to the log group.

```bash
terraform init
terraform apply -var config_bucket_name=<bucket> -var execution_role_arn=<role-arn>
```

This creates the task definition, its role, a log group and two S3 objects. It doesn't start a task: run the task definition in your own cluster.

## Testing

`terraform test` checks the wiring with a mocked AWS provider. The [ecs-firelens runtime case](../../tests/runtime/ecs-firelens/) starts the same filters and parsers in the real init image, loading them from disk instead of S3.

## Cleanup

```bash
terraform destroy -var config_bucket_name=<bucket> -var execution_role_arn=<role-arn>
```
