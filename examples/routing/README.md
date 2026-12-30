# Routing example

Sends errors and slow requests to CloudWatch Logs and everything else to S3. A processor parses the JSON lines first, because routes can only use fields that already exist. Another one marks fatal errors.

Routes and processors exist in YAML only, and need Fluent Bit 4.2 or later. They don't work with the AWS init image that ECS tasks with FireLens use.

```bash
terraform init
terraform apply
terraform output -raw yaml_config > fluent-bit.yaml
fluent-bit -c fluent-bit.yaml
```

Applying it creates no resources. Running Fluent Bit with it writes to CloudWatch Logs and S3, so that needs AWS credentials, an existing bucket and an existing log group, `/my-app/alerts`. Without the log group, the errors never arrive. Create it in Terraform, or let Fluent Bit do it with `auto_create_group` set to `true`.
