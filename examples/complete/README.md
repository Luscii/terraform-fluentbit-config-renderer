# Complete example

Uses every section type: service, input, filter, output, parser and multiline parser. The filter repeats a key, and the multiline parser joins Java stack traces into one record.

```bash
terraform init
terraform apply
terraform output -raw classic_config > fluent-bit.conf
terraform output -raw classic_parsers_config > parsers.conf
terraform output -raw yaml_config > fluent-bit.yaml
```

Start Fluent Bit with either format:

- classic: `fluent-bit -R parsers.conf -c fluent-bit.conf`
- YAML: `fluent-bit -c fluent-bit.yaml`

Applying it creates no resources. Running Fluent Bit with it writes to CloudWatch Logs, so that needs AWS credentials and an existing log group, `/ecs/my-app`.
