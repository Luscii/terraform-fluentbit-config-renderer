# Examples

| Example | Shows | Needs AWS |
|---|---|---|
| [basic](./basic/) | One input and one output | No |
| [complete](./complete/) | Every section type, a repeated key and a multiline parser | No |
| [ecs-firelens](./ecs-firelens/) | An ECS task that loads its filters and parsers from S3 | Yes |
| [routing](./routing/) | Errors to one output and the rest to another, with processors (YAML only) | No |

`basic`, `complete` and `routing` only render text, so applying them creates nothing:

```bash
cd examples/basic
terraform init
terraform apply
terraform output -raw classic_config
```

`./scripts/validate-examples.sh` checks all of them without AWS credentials. CI runs it on every pull request.
