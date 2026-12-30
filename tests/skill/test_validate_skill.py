"""Tests of scripts/validate-skill.py: a correct skill passes, and one mistake
for each check fails (SC-004).

    python3 -m unittest discover tests/skill
"""

import importlib.util
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("validate_skill", ROOT / "scripts/validate-skill.py")
check = importlib.util.module_from_spec(spec)
spec.loader.exec_module(check)

FRONTMATTER = "---\nname: luscii-config-renderer\ndescription: >-\n  Renders Fluent Bit\n  configuration.\n---\n"
TABLE = "\n## `tail`\n\n| Setting | Default | What it does |\n|---|---|---|\n"
MODULE = """
```hcl
module "logs" {
  source  = "registry.connectstudios.com/luscii/config-renderer/fluentbit"
  version = "1.0.0"

  inputs = [{ name = "dummy" }]
  outputs_ = [{ name = "cloudwatch_logs", extra_properties = [
    { key = "region", value = "eu-west-1" },
    { key = "log_group_name", value = "/acme/app" },
    { key = "log_stream_prefix", value = "app-" },
  ] }]
}
```
"""

# A `docker` that takes 4 seconds to download the image. Like the real one, it
# can only stop a container that exists. A container that nobody stops ends too,
# after 10 seconds, so that a mistake doesn't hang the test.
SLOW_DOCKER = """#!/usr/bin/env bash
cd "$(dirname "$0")"
download() { sleep 4; touch created; }
fluent_bit() {
  echo "[ warn] [engine] engine channel capacity is low, limiting flush requests in flight to 512"
  echo "stream processor started"
  for _ in $(seq 50); do [ ! -e stopped ] || exit 0; sleep 0.2; done
  echo "nobody stopped it"
}
case "$1" in
  create) download ;;
  start) fluent_bit ;;
  run) download; fluent_bit ;;
  stop) [ -e created ] && touch stopped ;;
esac
"""


# Only the newest version has a shared setting whose default differs per plugin.
NEWEST = mock.patch.object(check, "IMAGES", [check.IMAGES[0], check.VERSIONS[-1]])


class CheckerTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        check.SKILL = Path(temporary.name)
        check.problems.clear()
        self.write("SKILL.md", FRONTMATTER + "Use it.\n")

    def write(self, name, text):
        path = check.SKILL / name
        path.parent.mkdir(exist_ok=True)
        path.write_text(text)

    def expect(self, function, *messages):
        """The check finds exactly these problems."""
        check.problems.clear()
        function()
        found = "\n".join(check.problems)
        self.assertEqual(len(check.problems), len(messages), found)
        for message in messages:
            self.assertIn(message, found)

    # files

    def test_files(self):
        self.write("references/inputs.md", "[back](../SKILL.md#top) [docs](https://example.com)\n")
        self.expect(check.check_files)

    def test_no_skill(self):
        (check.SKILL / "SKILL.md").unlink()
        self.expect(check.check_files, "doesn't exist")

    def test_other_file(self):
        self.write("references/script.sh", "")
        self.expect(check.check_files, "only allows")

    def test_file_too_large(self):
        self.write("references/a.md", "x" * (64 * 1024 + 1))
        self.expect(check.check_files, "the registry allows 65536")

    def test_skill_too_large(self):
        for name in "abcde":
            self.write(f"references/{name}.md", "x" * 60 * 1024)
        self.expect(check.check_files, "the registry allows 262144")

    def test_too_many_files(self):
        for number in range(20):
            self.write(f"references/{number}.md", "")
        self.expect(check.check_files, "21 files")

    def test_links(self):
        self.write("references/a.md", "[a](missing.md) [b](../../README.md)\n")
        self.expect(check.check_files, "link missing.md", "link ../../README.md")

    def test_frontmatter(self):
        self.write("SKILL.md", f"---\nname: other\ndescription: {'x' * 1025}\nhooks: x\n---\n")
        self.expect(check.check_files, "name has to be", "1 to 1024", "doesn't allow hooks")

    # interface and coverage

    def test_interface(self):
        names = {n for v, attributes in check.variables().items() for n in [v, *attributes]}
        self.assertLessEqual({"outputs_", "extra_properties", "storage_type", "routes", "condition", "values"}, names)
        self.write("references/a.md", " ".join(f"`{n}`" for n in names))
        self.expect(check.check_interface)
        self.write("references/a.md", " ".join(f"`{n}`" for n in names - {"mem_buf_limit"}) + " mem_buf_limit")
        self.expect(check.check_interface, "`mem_buf_limit` of the input inputs")

    def test_coverage(self):
        pages = check.coverage()
        self.assertGreater(len(pages), 150)
        texts = {}
        for file, page in pages:
            url = check.DOCS + page.replace("pipeline/", "data-pipeline/", 1) if page.startswith("pipeline/") else check.DOCS + page
            texts.setdefault(file, []).append(f"[x]({url})")
        for file, links in texts.items():
            self.write(file if file == "SKILL.md" else f"references/{file}", "\n".join(links))
        self.expect(check.check_coverage)
        self.write("references/filters.md", "\n".join(l for l in texts["filters.md"] if not l.endswith("/grep)")))
        self.expect(check.check_coverage, "filters/grep")

    # tables

    @NEWEST
    def test_tables(self):
        self.write(
            "references/inputs.md",
            TABLE + "| `read_from_head` | `off` | |\n| `buffer_max_size` | `32k` | |\n| `db`, `path` | none | |\n"
            "\n| Input setting | Default |\n|---|---|\n| `mem_buf_limit` | `0` |\n"
            "\n| Service setting | Default |\n|---|---|\n| `storage.metrics` | `on` |\n",
        )
        self.write(
            "references/outputs.md",
            "| Output setting | Default | |\n|---|---|---|\n| `throttle` (5.1+) | `false` | |\n| `tls.verify_hostname` | `off` | |\n",
        )
        self.write("references/delivery.md", "| Input setting | Default | |\n|---|---|---|\n| `net.io_timeout` | `0s`, 5.x: varies | |\n")
        self.expect(check.check_tables)

    def test_no_tables(self):
        self.expect(check.check_tables, "has no tables with settings")

    def test_wrong_tables(self):
        self.write(
            "references/inputs.md",
            TABLE + "| `read_from_head` | `on` | |\n| `from_head` | | |\n\n## `tails`\n\n## `fluentbit_logs`\n"
            "\n| Service setting | |\n|---|---|\n| `storage.metric` | |\n",
        )
        self.write("references/outputs.md", "| Output setting | |\n|---|---|\n| `throttle` | |\n| `retry_limit` (5.1+) | |\n")
        self.expect(
            check.check_tables,
            *["the default of `read_from_head`"] * 2,  # one for each version
            "`from_head` doesn't exist",
            "no `tails` in inputs",
            "`fluentbit_logs` is not in",
            "`storage.metric` isn't a service setting",
            "`throttle` doesn't exist in amazon/aws-for-fluent-bit",
            "`retry_limit` also exists",
        )

    @NEWEST
    def test_wrong_defaults_of_shared_settings(self):
        self.write(
            "references/delivery.md",
            "| Output setting | Default | |\n|---|---|---|\n| `tls.verify_hostname` | `on` | |\n"
            "\n| Input setting | Default | |\n|---|---|---|\n| `net.io_timeout` | `0s` | |\n",
        )
        self.expect(
            check.check_tables,
            *["the default of `tls.verify_hostname` is 'off'"] * 2,  # one for each version
            "the default of `net.io_timeout` differs per plugin in fluent/fluent-bit",
        )

    def test_defaults_of_service_settings(self):
        table = "## `service`\n\n| Attribute | Default | |\n|---|---|---|\n| `flush` | `%s` | |\n\n| Service setting | Default | |\n|---|---|---|\n%s"
        right = "| `storage.metrics` | `on` | |\n| `scheduler.base`, `scheduler.cap` | `5`, `2000` | |\n"
        self.write("references/delivery.md", table % ("1", right))
        self.expect(check.check_tables)
        wrong = "| `storage.metrics` | `off` | |\n| `scheduler.base`, `scheduler.cap` | `5`, `200` | |\n| `hc_errors_count`, `hc_period` | `5` | |\n| `daemon` | `off` | |\n"
        self.write("references/delivery.md", table % ("5", wrong))
        self.expect(
            check.check_tables,
            "the default of `flush` is 1, not `5`",
            "the default of `storage.metrics` is on, not `off`",
            "the default of `scheduler.cap` is 2000, not `200`",
            "write a default for each setting",
            "the default of `daemon` isn't in service-defaults.toml",
        )

    def test_service_defaults_of_another_version(self):
        self.write("references/delivery.md", "| Service setting | Default |\n|---|---|\n| `storage.metrics` | `on` |\n")
        file = check.SKILL / "service-defaults.toml"
        file.write_text(check.SERVICE_DEFAULTS.read_text().replace('"4.2.2"', '"4.2.1"'))
        with mock.patch.object(check, "SERVICE_DEFAULTS", file):
            self.expect(check.check_tables, "compare it with Fluent Bit 4.2.2")

    def test_wrong_default_in_the_last_column(self):
        self.write(
            "references/delivery.md",
            "| Output setting | Default |\n|---|---|\n| `tls.verify_hostname` | `on` |\n"
            "\n| Output setting | What it does | Default |\n|---|---|---|\n| `tls.verify_hostname` | `off` | `on` |\n"
            "\n| Output setting | What it does |\n|---|---|\n| `tls.verify_hostname` | Checks the name |\n",
        )
        self.expect(check.check_tables, *["the default of `tls.verify_hostname` is 'off'"] * 4)  # two tables, two versions

    def test_same_value(self):
        for one, two in (("`On`", "true"), ("True", "on"), ("None", None), ("32K", "32768"), ("1MB", "1048576"), ("1.0", "1")):
            self.assertEqual(check.value(one), check.value(two))
        # Months and minutes.
        self.assertNotEqual(check.value("/%Y/%m"), check.value("/%Y/%M"))

    # examples

    def test_examples(self):
        self.write("references/a.md", MODULE + '\n```hcl wrong\nfilters = [{ name = "nope" }]\n```\n\n```hcl other\nresource "x" "y" {}\n```\n')
        self.write("references/b.md", '```hcl 5.x\noutputs_ = [{ name = "null", extra_properties = [{ key = "throttle", value = "true" }] }]\n```\n')
        self.expect(check.check_examples)

    def test_wrong_examples(self):
        bad = 'filters = [{ name = "grep", extra_properties = [{ key = "%s", value = "log x" }] }]'
        self.write(
            "references/a.md",
            f"```hcl\n{bad % 'regexp'}\n```\n\n```hcl\ninputs=[]\n```\n\n```hcl\nlocals {{}}\n```\n\n```hcl typo\n```\n",
        )
        # The first one: two versions, two formats.
        self.expect(check.check_examples, *["unknown configuration property 'regexp'"] * 4, "formatted", "isn't about this module", "unknown kind")

    def test_example_with_an_unknown_service_setting(self):
        self.write("references/a.md", '```hcl\nservice = { extra_properties = [{ key = "storage.metric", value = "on" }] }\n```\n')
        # Only the newest version says so, in both formats.
        self.expect(check.check_examples, "`storage.metric` isn't a service setting", *["unknown service property 'storage.metric'"] * 2)

    def test_example_with_a_service_setting_of_the_newest_version(self):
        example = '\nservice = { storage_path = "/tmp/fluent-bit", extra_properties = [{ key = "storage.rejected.limit", value = "5M" }] }\n```\n'
        self.write("references/a.md", "```hcl" + example)
        self.write("references/b.md", "```hcl 5.x" + example)
        self.expect(check.check_examples, "references/a.md:1: `storage.rejected.limit` isn't a service setting")

    def test_example_with_a_wrong_value(self):
        # The module can't check a variable, and it is `example` here.
        self.write("references/a.md", '```hcl\noutputs_ = [{ name = "null", retry_limit = "$${LIMIT}" }]\n```\n')
        self.expect(check.check_examples, *["invalid retry_limit"] * 4)

    def test_messages_that_look_like_expected_errors(self):
        mistakes = [
            "[2026/01/02 03:04:05] [ warn] [config] unknown service property 'storage.metadata', it has been ignored",
            "[2026/01/02 03:04:05] [error] [input:tail:tail.0] parser 'metadata' is not registered",
            "[2026/01/02 03:04:05] [error] [filter:parser:parser.0] requested parser 'credentials' not found",
            "[2026/01/02 03:04:05] [error] [output:loki:loki.0] invalid structured metadata map key, the name must start with '$'",
        ]
        expected = [
            "[2026/01/02 03:04:05] [ warn] [imds] unable to evaluate IMDS version",
            "[2026/01/02 03:04:05] [ warn] [net] getaddrinfo(host='collector.internal', err=11): Could not contact DNS servers",
            "[2026/01/02 03:04:05] [error] [output:forward:forward.0] no upstream connections available",
            "[2026/01/02 03:04:05] [ warn] [engine] failed to flush chunk '1-1.1.flb', retry in 9 seconds: task_id=0, input=dummy.0 > output=forward.0",
            "[2026/01/02 03:04:05] [ warn] [input:tail:tail.0] error scanning path: /var/log/app/*.log",
            "[2026/01/02 03:04:05] [error] [input:tail:tail.0] read error, check permissions: /var/log/app/*.log",
        ]
        self.assertEqual(check.errors("\n".join(mistakes + expected)), mistakes)

    def test_example_that_terraform_refuses(self):
        self.write("references/a.md", '```hcl\nfilters = [{ name = "grep", log_level = "loud" }]\n```\n')
        self.expect(check.check_examples, "Terraform can't render")

    def test_image_that_takes_long_to_download(self):
        self.write("bin/docker", SLOW_DOCKER)
        (check.SKILL / "bin/docker").chmod(0o755)
        self.write("case/fluent-bit.yaml", "")
        path = f"{check.SKILL / 'bin'}{os.pathsep}{os.environ['PATH']}"
        with mock.patch.dict(os.environ, PATH=path), mock.patch.object(check, "STARTUP_SECONDS", 1):
            running, log = check.start("image", check.SKILL / "case", "fluent-bit.yaml", seconds=1)
        self.assertTrue(running)
        self.assertEqual(log, "stream processor started\n")

    # warnings

    def test_warnings(self):
        case = {"config": 'filters = [{ name = "grep", extra_properties = [{ key = "exclude", value = "log a" }] }]', "input": "a\nb\n"}
        right = {**case, "records": [{"log": "b"}], "log": ""}
        self.expect(lambda: check.check_cases({"right": right}))
        self.expect(
            lambda: check.check_cases({"records": {**right, "records": [{"log": "a"}]}, "log": {**right, "log": "x"}, "starts": {**right, "starts": False}}),
            *["the records are"] * 2, *["doesn't log 'x'"] * 2, *["keeps running"] * 2,
        )  # fmt: skip

    def test_warnings_that_expect_no_records(self):
        case = {"config": 'filters = [{ name = "grep", extra_properties = [{ key = "exclude", value = "log a" }] }]', "input": "a\n"}
        self.expect(lambda: check.check_cases({"nothing": {**case, "records": []}}), "needs at least one record")
        self.expect(lambda: check.check_cases({"nothing": {**case, "old": {"records": []}}}), "needs at least one record")

    # trial

    def test_records_in_any_order(self):
        one, two = {"log": "a"}, {"log": "b"}
        self.assertEqual(check.comparable([one, two], False), check.comparable([two, one], False))
        self.assertNotEqual(check.comparable([one, one], False), check.comparable([one], False))

    def test_time_of_a_record(self):
        def right(delivered, *expected):
            got, want = check.compare(delivered, list(expected))
            return got == want

        self.assertTrue(right('app: [5.000000000, {"a":"b\\n"}]', {"date": 5, "a": "b"}))
        self.assertFalse(right('app: [6.000000000, {"a":"b"}]', {"date": 5, "a": "b"}))
        self.assertTrue(right('app: [6.000000000, {"a":"b"}]', {"a": "b"}))
        # A field called `date` is not the time of the record, and doesn't belong here.
        self.assertFalse(right('app: [6.000000000, {"a":"b","date":5}]', {"date": 5, "a": "b"}))
        self.assertFalse(right('app: [5.000000000, {"a":"b","date":5}]', {"date": 5, "a": "b"}))
        self.assertFalse(right('app: [5.000000000, {"a":"b","date":5}]', {"a": "b"}))

    def test_answer_with_a_comment_after_the_version(self):
        answer = f'module "logs" {{\n  source  = "{check.MODULE_SOURCE}"\n  version = "1.0.0" # the newest\n}}\n'
        self.assertNotIn("version", check.as_module("answer", answer))

    def test_source_that_is_almost_right(self):
        for wrong in ("-typo", "/", "?ref=main", "//modules/x"):
            answer = f'module "logs" {{\n  source = "{check.MODULE_SOURCE}{wrong}"\n  inputs = []\n}}\n'
            self.assertIsNone(check.as_module("answer", answer), wrong)

    def test_answer_for_the_test(self):
        config = (
            "pipeline:\n  inputs:\n    - name: tail\n      path: \"/logs/app.log*\"\n      storage.type: filesystem\n"
            "  filters:\n    - name: rewrite_tag\n      emitter_storage.type: filesystem\n  outputs:\n"
        )
        changed = check.for_test(config, {"path": "/logs/app.log"})
        self.assertIn("path: /case/input.log\n", changed)
        self.assertNotIn("storage.type", changed)

    def test_settings_that_leave_out_fields(self):
        config = (
            "pipeline:\n  filters:\n    - name: x\n      log_key: a\n  outputs:\n    - name: s3\n      region: eu-west-1\n"
            "      Log_Key: level\n    - name: opensearch\n      replace_dots: \"off\"\n    - name: http\n      body_key: $msg\n"
        )
        self.assertEqual(check.used(config, check.INCOMPLETE), ["body_key", "log_key"])
        # The name of a field, so not a way to turn it off.
        self.assertEqual(check.used(config.replace("level", '"false"'), check.INCOMPLETE), ["body_key", "log_key"])

    def test_trial(self):
        answers = check.SKILL / "answers"
        answers.mkdir()
        for path in (ROOT / "tests/skill/answers").glob("*.hcl"):
            (answers / path.name).write_text(path.read_text())
        self.expect(lambda: check.grade(answers))
        (answers / "1.hcl").write_text((answers / "1.hcl").read_text().replace("level debug", "level info"))
        (answers / "4.hcl").write_text((answers / "4.hcl").read_text().replace("reserve_data", "preserve_key"))
        (answers / "6.hcl").write_text((answers / "6.hcl").read_text().replace("no_limits", "3"))
        (answers / "2.hcl").write_text((answers / "2.hcl").read_text().replace('{ key = "bucket"', '{ key = "log_key", value = "msg" },\n{ key = "bucket"'))
        (answers / "5.hcl").write_text((answers / "5.hcl").read_text().replace("(?<time>", "(?:"))
        (answers / "3.hcl").unlink()
        self.expect(lambda: check.grade(answers), "task 1: cloudwatch_logs got", "task 2: `log_key`", "task 4: datadog got", "task 6: the kinesis_firehose output has nothing like", "task 5: http got", "task 3: no module block")

    def test_trial_with_answers_that_are_almost_right(self):
        answers = check.SKILL / "answers"
        answers.mkdir()
        for name, right, wrong in (
            ("1", '"/acme/orders"', '"/acme/orders-old"'),
            ("2", '{ key = "region"', '{ key = "log_key", value = "false" },\n{ key = "region"'),
            ("3", '{ key = "port", value = "443" },', ""),
            # FireLens can't load YAML, the only format with processors, and has its own input.
            ("4", "outputs_ = [{", 'inputs = [{ name = "forward" }]\n  outputs_ = [{ processors = [{ name = "sql", extra_properties = [{ key = "query", value = "SELECT * FROM STREAM;" }] }],'),
            ("5", 'value = "443"', 'value = "4430"'),
        ):  # fmt: skip
            text = (ROOT / f"tests/skill/answers/{name}.hcl").read_text()
            self.assertIn(right, text)
            (answers / f"{name}.hcl").write_text(text.replace(right, wrong, 1))
        (answers / "6.hcl").write_text((ROOT / "tests/skill/answers/6.hcl").read_text())
        self.expect(
            lambda: check.grade(answers),
            "task 1: the cloudwatch_logs output has nothing like", "task 2: `log_key`", "task 3: the opensearch output has nothing like",
            "task 4: has an input", "task 4: has no classic files", "task 5: the http output has nothing like",
        )  # fmt: skip

    def test_trial_with_other_capitals(self):
        answers = check.SKILL / "answers"
        answers.mkdir()
        for name, right, wrong in (
            ("1", '"/acme/orders"', '"/ACME/orders"'),
            ("2", '"acme-logs"', '"Acme-logs"'),
            ("3", '"/var/log/app/app.log"', '"/var/log/App/app.log"'),
            ("4", '{DD_API_KEY}', '{dd_api_key}'),
            # Fluent Bit takes these the same.
            ("5", '{ key = "tls", value = "on" }', '{ key = "TLS", value = "On" }'),
            ("6", "no_limits", "No_Limits"),
        ):  # fmt: skip
            text = (ROOT / f"tests/skill/answers/{name}.hcl").read_text()
            self.assertIn(right, text)
            (answers / f"{name}.hcl").write_text(text.replace(right, wrong, 1))
        self.expect(
            lambda: check.grade(answers),
            "task 1: the cloudwatch_logs output has nothing like", "task 2: the s3 output has nothing like",
            "task 3: opensearch got []", "task 4: the datadog output has nothing like",
        )  # fmt: skip

    def test_trial_with_almost_the_same_host(self):
        answers = check.SKILL / "answers"
        answers.mkdir()
        hosts = {"3": "search.example.com", "4": "http-intake.logs.datadoghq.eu", "5": "logs.example.com"}
        for path in (ROOT / "tests/skill/answers").iterdir():
            host = hosts.get(path.stem, "")
            self.assertIn(host, path.read_text())
            (answers / path.name).write_text(path.read_text().replace(host, host.replace(".", "-", 1)) if host else path.read_text())
        self.expect(
            lambda: check.grade(answers),
            "task 3: the opensearch output has nothing like", "task 4: the datadog output has nothing like", "task 5: the http output has nothing like",
        )  # fmt: skip

    def test_settings_in_the_wrong_place(self):
        task = {
            "path": "/var/log/app/audit.log",
            "service": ['storage.path: "?/data'],
            "tail": ['storage.type: "?filesystem', 'db: "?/data/.+'],
            "outputs": {"http": ['port: "?443']},
        }
        service, tail = '  storage.path: "/data"\n', '      path: "/var/log/app/audit.log"\n'
        storage, database = '      storage.type: "filesystem"\n', '      db: "/data/tail.db"\n'
        dummy, port = '    - Name: "dummy"\n', '      port: "443"\n'

        def missing(service, inputs, output=port):
            return check.missing_lines(f'service:\n{service}pipeline:\n  inputs:\n{inputs}  outputs:\n    - Name: "http"\n{output}', task)

        tail = '    - Name: "tail"\n' + tail
        no_storage = """the input for /var/log/app/audit.log has nothing like 'storage.type: "?filesystem'"""
        no_database = """the input for /var/log/app/audit.log has nothing like 'db: "?/data/.+'"""
        self.assertEqual(missing(service, tail + storage + database), [])
        self.assertEqual(missing(service, dummy + tail + storage + database), [])
        self.assertEqual(missing(service + '  storage.type: "filesystem"\n', tail + database), [no_storage])
        self.assertEqual(missing(service, tail + dummy + storage + database), [no_storage, no_database])
        self.assertEqual(missing(service, tail + storage + database + tail), [no_storage, no_database])
        self.assertEqual(missing(service, tail + database, storage + port), [no_storage])
        self.assertEqual(missing("", tail + '      storage.path: "/data"\n' + storage + database), ["""the service has nothing like 'storage.path: "?/data'"""])
        self.assertEqual(missing(service, dummy + storage + database), ["no input reads /var/log/app/audit.log"])
        self.assertEqual(missing(service + '  port: "443"\n', tail + storage + database, ""), ["""the http output has nothing like 'port: "?443'"""])

    def test_trial_with_storage_in_the_service(self):
        answers = check.SKILL / "answers"
        answers.mkdir()
        text = (ROOT / "tests/skill/answers/6.hcl").read_text()
        wrong = text.replace(', storage_type = "filesystem"', "").replace(
            'storage_path = "/var/fluent-bit/storage"',
            'storage_path = "/var/fluent-bit/storage", extra_properties = [{ key = "storage.type", value = "filesystem" }]',
        )
        self.assertEqual(wrong.count("filesystem"), 1)
        (answers / "6.hcl").write_text(wrong)
        others = [f"task {number}: no module block" for number in range(1, 6)]
        self.expect(lambda: check.grade(answers), *others, "task 6: the input for /var/log/app/audit.log has nothing like 'storage.type")

    def test_trial_with_another_index(self):
        answers = check.SKILL / "answers"
        answers.mkdir()
        text = (ROOT / "tests/skill/answers/3.hcl").read_text()
        index = '{ key = "index", value = "app-logs" }'
        self.assertEqual(text.count(index), 1)
        others = [f"task {number}: no module block" for number in (1, 2, 4, 5, 6)]
        for state, problems in (("on", ["task 3: `logstash_format` sends the records somewhere else"]), ("off", [])):
            (answers / "3.hcl").write_text(text.replace(index, index + ', { key = "Logstash_Format", value = "%s" }' % state))
            self.expect(lambda: check.grade(answers), *others, *problems)

    def test_trial_that_skips_existing_lines(self):
        answers = check.SKILL / "answers"
        answers.mkdir()
        text = (ROOT / "tests/skill/answers/6.hcl").read_text()
        setting = '    { key = "read_from_head", value = "true" },\n'
        others = [f"task {number}: no module block" for number in range(1, 6)]
        for change in ("", setting.replace("true", "false")):
            (answers / "6.hcl").write_text(text.replace(setting, change))
            self.expect(lambda: check.grade(answers), *others, "task 6: the input for /var/log/app/audit.log has nothing like 'read_from_head")

    def test_trial_with_one_wrong_destination(self):
        answers = check.SKILL / "answers"
        answers.mkdir()
        for path in (ROOT / "tests/skill/answers").glob("*.hcl"):
            (answers / path.name).write_text(path.read_text())
        text = (answers / "2.hcl").read_text()
        extra = '{ name = "http", alias = "copy", extra_properties = [{ key = "host", value = "logs.example.com" }] },\n    '
        for wrong, message in (
            # The first of the two s3 outputs, for the errors.
            (text.replace('"acme-logs"', '"wrong-bucket"', 1), "task 2: the s3 output has nothing like 'bucket"),
            (text.replace('"eu-west-1"', '"eu-west-2"', 1), "task 2: the cloudwatch_logs output has nothing like 'region"),
            (text.replace('"archive-errors"]', '"archive-errors", "copy"]').replace("outputs_ = [\n    ", "outputs_ = [\n    " + extra), "task 2: also sends records to http"),
        ):  # fmt: skip
            self.assertNotEqual(wrong, text)
            (answers / "2.hcl").write_text(wrong)
            self.expect(lambda: check.grade(answers), message)


if __name__ == "__main__":
    unittest.main()
