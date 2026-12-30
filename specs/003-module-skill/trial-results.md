# Trial results (SC-001)

Done on 2026-12-30 with the 12 tasks in `tests/skill/trial.toml`. **SC-001 is
met: with the skill, 12 of 12 tasks are right.** Without it, 11 of 12 are.

## How

- Every answer came from a new assistant (Claude Sonnet) that couldn't run or
  test anything and couldn't search the web. The logs of its file access show
  that it read only the files below.
- **With the skill:** one assistant for each task, with only the skill.
- **Without the skill:** three assistants with four unrelated tasks each. They
  had `variables.tf` and `outputs.tf`, because the registry always shows
  those. So this measures what the skill adds to the module's own
  documentation.
- `scripts/validate-skill.py trial` graded the configurations. The assistant
  that built the skill judged the reviews and diagnoses, using `finds`.

## Results

| Task | Without | With, round 1 | With, round 2 |
|---|---|---|---|
| 1. JSON to CloudWatch | **wrong** | right | right |
| 2. S3, and errors to CloudWatch | right | right | right |
| 3. Java stack traces to OpenSearch | right | **wrong** | right, twice |
| 4. FireLens to Datadog | right | right | right |
| 5. Access log over HTTPS | right | right | right |
| 6. Audit logs to Firehose | right | right | right |
| 7. Review: unknown attributes | right | right | not repeated |
| 8. Review: newer setting, password | right | right | not repeated |
| 9. Review: route before filter | right | right | not repeated |
| 10. Fields gone after parsing | right | right | not repeated |
| 11. File stops halfway | right | right | not repeated |
| 12. FireLens tag | right | right | not repeated |

- **Task 1 without the skill:** `time_format` had `%L`, but the times have no
  milliseconds. So no time was read, and `time` stayed in the record.
- **Task 3 in round 1:** the rule assumed that every message starts with a
  date. The skill's only example of own rules did the same.

## What changed after round 1

- `parsers.md` starts with rules that fit any log line of a Java or Python
  application. It warns against guessing what a line starts with.
- New: the built-in parsers `java` and `python` make two records of a log
  line and its stack trace. The skill recommended `java` before.
- Three cases in `tests/skill/warnings.toml` prove this in both versions.
- `s3` adds a field `date`; the skill now says how to leave it out.
- The grader refused three correct answers: with a comment after `version`,
  with `emitter_storage.type`, and with `*` after the path. Both sets of answers
  were graded again after that was fixed.

## What the grading doesn't show

The six configurations, the skill's from round 2:

| Setting | Without | With |
|---|---|---|
| `retry_limit`: by default, records are dropped after one retry | 1 of 6 | 6 of 6 |
| `skip_long_lines` on: by default, `tail` stops at a line over 32 KB | 0 of 6 | 5 of 6 |

Task 4 has no `tail` input, so it doesn't need `skip_long_lines`.

## Limits

- One or two answers for each task: another run can turn out differently.
- The tasks are easy for an assistant that has the module's documentation. The
  skill's gain is mostly in what the task doesn't ask for, such as retries.
- Assistants read more than SC-005 expects: 3 or 4 files for tasks 10 to 12,
  while each answer is in one reference.
