#!/usr/bin/env python3
"""Check the skill in skill/ against the registry, the module and Fluent Bit.

Assistants repeat what the skill says, so everything in it that can be checked
is checked here:

  files      the registry's rules for a skill, and the links
  interface  every input and attribute of the module is mentioned
  coverage   every page in docs-coverage.md is linked where it should be
  tables     plugins, settings and defaults, against `fluent-bit -J`, and for
             `service` against tests/skill/service-defaults.toml
  examples   every example renders and starts in Fluent Bit
  warnings   tests/skill/warnings.toml: Fluent Bit does what the skill warns about

How the skill is written tells this script what to check:

  ```hcl          a module block, or only some of its inputs: must start
  ```hcl 5.x      the same, only for the newest version
  ```hcl wrong    a mistake: not started (warnings.toml covers those)
  ```hcl other    Terraform for something else: only the formatting

  A heading with `plugin` and a table with the columns Setting and Default is
  compared with that plugin. "Input setting", "Filter setting", "Output setting"
  and "Service setting" are for settings that many plugins have.
  `name` (5.1+) exists in the newest version only.

Usage:
  ./scripts/validate-skill.py                    # everything
  ./scripts/validate-skill.py files tables       # some of it
  ./scripts/validate-skill.py trial <directory>  # grade the answers 1.hcl, 2.hcl...

Requires: Python 3.11, terraform and docker.
"""

import functools
import json
import os
import re
import subprocess
import sys
import tempfile
import threading
import time
import tomllib
import uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SKILL = Path(os.environ.get("SKILL_DIR", ROOT / "skill"))
WARNINGS = ROOT / "tests/skill/warnings.toml"
TRIAL = ROOT / "tests/skill/trial.toml"
SERVICE_DEFAULTS = ROOT / "tests/skill/service-defaults.toml"
COVERAGE = ROOT / "specs/003-module-skill/docs-coverage.md"
DOCS = "https://docs.fluentbit.io/manual/"

SKILL_NAME = "luscii-config-renderer"
MODULE_SOURCE = "registry.connectstudios.com/luscii/config-renderer/fluentbit"
PARALLEL = int(os.environ.get("PARALLEL", "12"))
STARTUP_SECONDS = 30

# The versions are named in one place, scripts/test-runtime.sh. The skill is about
# the first two: the older and the newer AWS image.
VERSIONS = os.environ.get("FLUENT_BIT_IMAGES", "").split() or re.search(
    r"FLUENT_BIT_IMAGES:-([^}]+)\}", (ROOT / "scripts/test-runtime.sh").read_text()
)[1].split()
IMAGES = VERSIONS[:2]

# Containers have no network, no credentials and no log files, so these messages
# say nothing about the example. They name the part of Fluent Bit that reports
# them: words alone also fit "parser 'metadata' is not registered".
EXPECTED_ERRORS = re.compile(
    r"\] \[(aws_client|aws_credentials|http_client|imds|io|net|upstream)\] |"
    r"\] \[engine\] (failed to flush chunk|chunk .* (cannot be|is not) retried)|"
    r"\] \[input:[^]]+\] (read error, check permissions|error scanning path): /var/log/|"
    r"\] \[output:[^]]+\] .*("
    r"no upstream|could not connect|connection (refused|failed|error|initialization error)|broken connection|"
    r"getaddrinfo|Network is unreachable|Failed to (send|create|upload|flush)|PutRecordBatch|PutLogEvents|"
    r"Could not (get|initiate))",
    re.I,
)

problems: list[str] = []


def problem(where, what):
    problems.append(f"{where}: {what}")


def skill_files():
    return sorted(p for p in SKILL.rglob("*") if p.is_file())


def name_of(path):
    return str(path.relative_to(SKILL))


def run(*args, **kwargs):
    return subprocess.run(args, capture_output=True, text=True, errors="replace", **kwargs)


# --- Reading the skill -------------------------------------------------------


def blocks(path):
    """The code blocks: (line number, info string, text)."""
    found, start, info, lines = [], None, "", []
    for number, line in enumerate(path.read_text().splitlines(), 1):
        if start is None and (m := re.match(r"\s*```(.*)$", line)):
            start, info, lines = number, m[1].strip(), []
        elif start is not None and line.strip() == "```":
            found.append((start, info, "\n".join(lines)))
            start = None
        elif start is not None:
            lines.append(line)
    if start is not None:
        problem(f"{name_of(path)}:{start}", "this code block has no end")
    return found


def prose(path):
    """The lines outside code blocks: (line number, text)."""
    inside, found = False, []
    for number, line in enumerate(path.read_text().splitlines(), 1):
        if re.match(r"\s*```", line):
            inside = not inside
        elif not inside:
            found.append((number, line))
    return found


def variables():
    """Each input of the module, with all attribute names inside its type."""
    found = {}
    for name, body in re.findall(
        r'^variable "(\w+)" \{\n(.*?)^\}', (ROOT / "variables.tf").read_text(), re.M | re.S
    ):
        kind = re.search(r"^  type\s*=(.*?)^  (?:default|description|nullable)\b", body, re.M | re.S)
        found[name] = sorted(set(re.findall(r"^\s+(\w+)\s*=", kind[1], re.M)))
    return found


# --- files, interface and coverage -------------------------------------------


def check_files():
    files = skill_files()
    if not (SKILL / "SKILL.md").is_file():
        problem("skill/SKILL.md", "doesn't exist")
        return "no skill"
    if len(files) > 20:
        problem("skill/", f"has {len(files)} files, the registry allows 20")
    if (total := sum(p.stat().st_size for p in files)) > 256 * 1024:
        problem("skill/", f"is {total} bytes, the registry allows {256 * 1024}")
    links = 0
    for path in files:
        name = name_of(path)
        if not re.fullmatch(r"(?:SKILL|references/[A-Za-z0-9][\w.-]*)\.md", name):
            problem(name, "the registry only allows SKILL.md and references/<name>.md")
            continue
        if path.stat().st_size > 64 * 1024:
            problem(name, f"is {path.stat().st_size} bytes, the registry allows {64 * 1024}")
        try:
            path.read_text("utf-8")
        except UnicodeDecodeError:
            problem(name, "isn't UTF-8")
            continue
        for number, line in prose(path):
            for target in re.findall(r"\]\(([^)\s]+)", line):
                links += 1
                if re.match(r"https://|#", target):
                    continue
                goal = (path.parent / target.split("#")[0]).resolve()
                if not goal.is_relative_to(SKILL.resolve()) or not goal.is_file():
                    problem(f"{name}:{number}", f"the link {target} doesn't point to a file of the skill")
    check_frontmatter()
    return f"{len(files)} files, {total} bytes, {links} links"


def check_frontmatter():
    text = (SKILL / "SKILL.md").read_text()
    if not (m := re.match(r"---\n(.*?)\n---\n", text, re.S)):
        problem("SKILL.md", "doesn't start with frontmatter")
        return
    fields, key = {}, None
    for line in m[1].splitlines():
        if (f := re.match(r"([\w-]+):\s*(.*)$", line)) :
            key = f[1]
            fields[key] = "" if f[2] in (">-", ">", "|", "|-") else f[2].strip("\"'")
        elif key and line.startswith(" "):
            fields[key] = f"{fields[key]} {line.strip()}".strip()
        else:
            problem("SKILL.md", f"can't read this line of the frontmatter: {line}")
    for extra in fields.keys() - {"name", "description", "license", "compatibility", "metadata"}:
        problem("SKILL.md", f"the registry doesn't allow {extra} in the frontmatter")
    if fields.get("name") != SKILL_NAME:
        problem("SKILL.md", f"the name has to be {SKILL_NAME}")
    if not 0 < len(fields.get("description", "")) <= 1024:
        problem("SKILL.md", "the description has to be 1 to 1024 characters long")
    if len(fields.get("compatibility", "")) > 500:
        problem("SKILL.md", "compatibility can be at most 500 characters long")


def check_interface():
    text = "\n".join(p.read_text() for p in skill_files())
    code = "\n".join(re.findall(r"```.*?```|`[^`\n]+`", text, re.S))
    count = 0
    for variable, attributes in variables().items():
        for name in [variable, *attributes]:
            count += 1
            if not re.search(rf"\b{name}\b", code):
                problem("skill/", f"doesn't mention `{name}` of the input {variable}")
    return f"{count} inputs and attributes"


def coverage():
    """Which file has to link to which page, from docs-coverage.md."""
    file, prefix, found = None, "", []
    for line in COVERAGE.read_text().splitlines():
        if line.startswith("## "):
            m = re.search(r"→ `([\w-]+\.md)`", line)
            file, prefix = m and m[1], ""
        elif m := re.search(r"Pages in `([^`]+)`", line):
            prefix = m[1]
        elif file and (m := re.match(r"\| (Full|Brief|Link)\b[^|]*\|(.*)\|$", line)):
            found += [(file, prefix + page) for page in re.findall(r"`([^`]+)`", m[2])]
    return found


def check_coverage():
    pages = coverage()
    for file, page in pages:
        path = SKILL / ("SKILL.md" if file == "SKILL.md" else f"references/{file}")
        url = DOCS + re.sub(r"^pipeline/", "data-pipeline/", page)
        if not path.is_file() or not re.search(re.escape(url) + r"(?![\w/-])", path.read_text()):
            problem(file, f"doesn't link to {url}")
    return f"{len(pages)} pages"


# --- tables ------------------------------------------------------------------

KINDS = {
    "inputs.md": "inputs",
    "filters.md": "filters",
    "processors-and-routes.md": "processors",
    "outputs.md": "outputs",
}


def schema(image):
    """{kind: {plugin: {setting: default}}} of one version, and under "shared" the
    settings that a kind of plugin has in common: {kind: {setting: {defaults}}}."""
    done = run("docker", "run", "--rm", "--entrypoint", "/fluent-bit/bin/fluent-bit", image, "-J")
    try:
        data = json.loads(done.stdout[done.stdout.index("{") :])
    except ValueError:
        sys.exit(f"{image} doesn't print its settings: {done.stderr[:500]}")
    found = {
        kind: {
            plugin["name"]: {
                p["name"].lower(): p.get("default")
                for group in plugin["properties"].values()
                for p in group
            }
            for plugin in data[kind]
        }
        for kind in ("inputs", "filters", "processors", "outputs")
    }
    found["shared"] = {kind: {} for kind in found}
    for kind, settings in found["shared"].items():
        for plugin in data[kind]:
            for group, properties in plugin["properties"].items():
                for p in properties if group != "options" else ():  # the plugin's own
                    settings.setdefault(p["name"].lower(), set()).add(value(p.get("default")))
    found["version"] = data["fluent-bit"]["version"]
    return found


def value(text):
    """The same value for 32k and 32768, for on and true, for none and nothing.
    Capitals count in other text: %m is the month and %M are the minutes."""
    text = ("" if text is None else str(text)).strip().strip("`\"'")
    if m := re.fullmatch(r"(\d+(?:\.\d+)?)([kmg])b?", text.lower()):
        return str(int(float(m[1]) * 1024 ** " kmg".index(m[2])))
    if m := re.fullmatch(r"(\d+)\.0+", text):
        return m[1]
    words = {"true": "true", "on": "true", "yes": "true", "false": "false", "off": "false", "no": "false", "none": "", "null": ""}
    return words.get(text.lower(), text)


def tables(path):
    """Rows of the settings tables: (line, heading, first column's title, cells,
    default). The default is None if the table has no column for it."""
    heading, title, column, found = "", None, None, []
    for number, line in prose(path):
        if line.startswith("#"):
            heading, title = line, None
        elif not line.startswith("|"):
            title = None
        else:
            cells = [c.strip() for c in re.split(r"(?<!\\)\|", line)[1:-1]]
            if title is None:
                title = cells[0]
                column = next((n for n, cell in enumerate(cells) if cell.lower() == "default"), None)
            elif (re.fullmatch(r"((Input|Filter|Output|Service) s|S)etting", title) or (title, heading) == ("Attribute", "## `service`")) and not set(cells[0]) <= set("-: "):
                default = None if column is None else "".join(cells[column : column + 1])
                found.append((number, heading, title, cells, default))
    return found


def check_tables():
    with ThreadPoolExecutor() as pool:
        old, new = pool.map(schema, IMAGES)
    settings = plugins = 0
    service, defaults = {}, []
    for path in skill_files():
        kind = KINDS.get(path.name)
        if kind:
            for number, line in prose(path):
                if m := re.match(r"##+ `([\w-]+)`(.*)", line):
                    plugins += 1
                    # A filter can also be used as a processor.
                    known = [v[kind] | (v["filters"] if kind == "processors" else {}) for v in (old, new)]
                    newer = "+)" in m[2]
                    if m[1] not in known[1]:
                        problem(f"{name_of(path)}:{number}", f"Fluent Bit has no `{m[1]}` in {kind}")
                    elif (m[1] in known[0]) == newer:
                        problem(f"{name_of(path)}:{number}", f"`{m[1]}` is {'' if newer else 'not '}in {IMAGES[0]}")
        for number, heading, title, cells, written in tables(path):
            where = f"{name_of(path)}:{number}"
            names = re.findall(r"`([^`]+)`", cells[0])
            newer = "+)" in cells[0]
            if not names:
                problem(where, "the first column has no `setting`")
            settings += len(names)
            if title in ("Service setting", "Attribute"):
                defaults.append((where, names, written))
                if title != "Attribute":  # the interface check covers those
                    service |= {n: (where, newer) for n in names}
                continue
            if title == "Setting":
                plugin = re.search(r"`([\w-]+)`", heading)
                if not kind or not plugin:
                    problem(where, "the heading above this table doesn't name a plugin")
                    continue
                have = [v[kind].get(plugin[1]) or v["filters"].get(plugin[1], {}) for v in (old, new)]
            else:
                group = title.split()[0].lower() + "s"
                have = [v["shared"][group] for v in (old, new)]
            for name in (n.lower() for n in names):
                if name not in have[1]:
                    problem(where, f"`{name}` doesn't exist in {IMAGES[1]}")
                elif newer and name in have[0]:
                    problem(where, f"`{name}` also exists in {IMAGES[0]}")
                elif not newer and name not in have[0]:
                    problem(where, f"`{name}` doesn't exist in {IMAGES[0]}; say which version has it")
                elif written is not None:
                    # "`1`" or "`1`, 5.x: `3`", and "varies" for a shared setting
                    first, _, second = written.partition("5.x:")
                    for text, version, image in ((first.strip(" ,"), have[0], IMAGES[0]), (second or first.strip(" ,"), have[1], IMAGES[1])):
                        if name not in version:
                            continue
                        default = version[name]
                        if isinstance(default, set):
                            if len(default) > 1:
                                if value(text) != "varies":
                                    problem(where, f"the default of `{name}` differs per plugin in {image}: write `varies`, not {text}")
                                continue
                            default = {"true": "on", "false": "off"}.get(*default, *default)
                        if value(text) != value(default):
                            problem(where, f"the default of `{name}` is {default!r} in {image}, not {text}")
    check_service(service)
    check_service_defaults(defaults, (old["version"], new["version"]))
    if not settings:
        problem("skill/", "has no tables with settings")
    return f"{plugins} plugins, {settings} settings"


def check_service(names):
    """`-J` has no service settings, but the newest version reports unknown ones."""
    if not names:
        return
    lines = "\n".join(f'  {n}: "1"' for n in names)
    config = f"service:\n{lines}\npipeline:\n  inputs:\n    - name: dummy\n  outputs:\n    - name: 'null'\n      match: '*'\n"
    with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as directory:
        folder = Path(directory)
        write(folder / "fluent-bit.yaml", config)
        _, log = start(IMAGES[1], folder, "fluent-bit.yaml", seconds=2)
    unknown = re.findall(r"unknown service property '([^']+)'", log)
    absent = missing_service(names)
    for name, (where, newer) in names.items():
        if name in unknown:
            problem(where, f"`{name}` isn't a service setting")
        elif newer and name not in absent:
            problem(where, f"`{name}` also exists in {IMAGES[0]}")
        elif not newer and name in absent:
            problem(where, f"`{name}` doesn't exist in {IMAGES[0]}; say which version has it")


def check_service_defaults(rows, versions):
    """The defaults can't be read from the program, so the file says which versions
    it was compared with."""
    known = tomllib.loads(SERVICE_DEFAULTS.read_text())
    for version in versions:
        if rows and version not in known["versions"]:
            problem(SERVICE_DEFAULTS.name, f"compare it with Fluent Bit {version}")
    for where, names, written in rows:
        if written is None:
            continue
        texts = [text.strip() for text in written.split(",")]
        if len(texts) != len(names):
            problem(where, "write a default for each setting in this row")
            continue
        for name, text in zip(names, texts):
            if name not in known["defaults"]:
                problem(where, f"the default of `{name}` isn't in {SERVICE_DEFAULTS.name}")
            elif value(text) != value(default := known["defaults"][name]):
                problem(where, f"the default of `{name}` is {default}, not {text}")


@functools.cache
def program(image):
    done = subprocess.run(["docker", "run", "--rm", "--entrypoint", "cat", image, "/fluent-bit/bin/fluent-bit"], capture_output=True)
    if done.returncode:
        sys.exit(f"Can't read the program in {image}: {done.stderr.decode()[:500]}")
    return done.stdout.lower()


def missing_service(names):
    """Those that the version on ECS doesn't have. It ignores them without a
    message, but the names it does know are in the program."""
    return [n for n in names if n.lower().encode() + b"\0" not in program(IMAGES[0])]


def service_names(config):
    section = re.search(r"^service:\n((?: .*\n)*)", config, re.M)
    return re.findall(r"^  ([\w.]+):", section[1], re.M) if section else []


# --- Rendering and starting --------------------------------------------------


def write(path, text):
    path.write_text(text)
    # Containers may run as another user than the one that owns the directory.
    path.chmod(0o644)
    path.parent.chmod(0o755)


def as_module(name, text, extra_input="", extra_output=""):
    """The Terraform for one example, or None when it isn't about this module."""
    inputs = list(variables())
    if re.search(rf'^\s*source\s*=\s*"{re.escape(MODULE_SOURCE)}"', text, re.M):
        text = re.sub(r'^\s*version\s*=\s*"[^"]*".*\n', "", text, flags=re.M)
        text = re.sub(r'(^\s*source\s*=\s*)"[^"]*"', rf'\1"{ROOT}"', text, flags=re.M)
        return re.sub(r'^module "[^"]+"', f'module "{name}"', text, count=1, flags=re.M) + "\n"
    given = [v for v in inputs if re.search(rf"^{v}\s*=", text, re.M)]
    if not given:
        return None
    if "inputs" not in given:
        text += extra_input or '\ninputs = [{ name = "dummy" }]\n'
    if "outputs_" not in given:
        text += extra_output or '\noutputs_ = [{ name = "null" }]\n'
    return f'module "{name}" {{\n  source = "{ROOT}"\n{text}\n}}\n'


FILES = {"yaml_config": "fluent-bit.yaml", "classic_config": "fluent-bit.conf", "classic_parsers_config": "parsers.conf"}


def render(modules, folder):
    """Render everything in one apply: {name: directory}. {} after an error."""
    main = "".join(modules.values()) + "".join(
        f'output "{name}" {{\n  value = {{\n'
        + "".join(f"    {output} = module.{name}.{output}\n" for output in FILES)
        + "  }\n}\n"
        for name in modules
    )
    write(folder / "main.tf", main)
    for command in (["init", "-backend=false"], ["apply", "-auto-approve"]):
        done = run("terraform", f"-chdir={folder}", *command, "-input=false", "-no-color")
        if done.returncode:
            return {}, done.stderr
    outputs = json.loads(run("terraform", f"-chdir={folder}", "output", "-json").stdout)
    for name in modules:
        (folder / name).mkdir()
        for output, file in FILES.items():
            if text := outputs[name]["value"].get(output):
                write(folder / name / file, text)
    return {name: folder / name for name in modules}, ""


def start(image, folder, config, seconds=4, enough=lambda log: False, writable=None):
    """Start Fluent Bit without network. Returns (still running at the end, log)."""
    name = f"fluentbit-skill-{uuid.uuid4().hex[:12]}"
    text = (folder / config).read_text()
    variables_ = [f"--env={v}=example" for v in sorted(set(re.findall(r"\$\{(\w+)\}", text))) if v != "NOT_SET"]
    # Directories the configuration writes to, which a mount gives in reality.
    state = {str(Path(p).parent) for p in re.findall(r"^\s*db:? +[\"']?(/[^\s\"']+)", text, re.M | re.I)}
    state |= set(re.findall(r"^\s*(?:storage\.path|store_dir):? +[\"']?(/[^\s\"']+)", text, re.M | re.I))
    parsers = ["-R", "/case/parsers.conf"] if config.endswith(".conf") and (folder / "parsers.conf").exists() else []
    command = [
        "docker", "create", "--rm", "--name", name, "--network", "none", *variables_,
        *(f"--tmpfs={directory}" for directory in sorted(state)),
        "-v", f"{folder}:/case:ro", *(["-v", f"{writable}:/out"] if writable else []),
        "--entrypoint", "/fluent-bit/bin/fluent-bit", image, *parsers, "-c", f"/case/{config}",
    ]  # fmt: skip
    # This downloads the image if necessary. Only then does the clock start, and
    # is there a container that `docker stop` can stop.
    created = run(*command)
    if created.returncode:
        return False, created.stderr
    process = subprocess.Popen(["docker", "start", "--attach", name], stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    output = bytearray()
    reader = threading.Thread(target=lambda: [output.extend(line) for line in process.stdout])
    reader.start()

    def log():
        text = re.sub(r"\x1b\[[0-9;]*m", "", output.decode(errors="replace"))
        # The answer to our own `docker stop`, and a sign that many containers run at once.
        return re.sub(r".*\[engine\] (service will shutdown|engine channel capacity is low).*\n?", "", text)

    until = time.monotonic() + STARTUP_SECONDS
    while "stream processor started" not in log() and process.poll() is None and time.monotonic() < until:
        time.sleep(0.2)
    until = time.monotonic() + seconds
    while process.poll() is None and time.monotonic() < until and not enough(log()):
        time.sleep(0.2)
    if process.poll() is None:
        time.sleep(1)  # let what should NOT be there arrive too
    running = process.poll() is None
    run("docker", "stop", "-t", "2", name)
    process.wait()
    reader.join()
    process.stdout.close()
    return running, log()


def errors(log):
    """Errors and warnings that say something about the configuration, before we
    stopped it. A wrong value is often only a warning: Fluent Bit then uses the default."""
    return [
        line
        for line in log.partition("[engine] caught signal")[0].splitlines()
        if re.search(r"\[ ?(error|warn)\]", line) and not EXPECTED_ERRORS.search(line)
    ]


def in_parallel(function, jobs):
    with ThreadPoolExecutor(PARALLEL) as pool:
        list(pool.map(lambda job: function(*job), jobs))


# --- examples ----------------------------------------------------------------


def check_examples():
    modules, places, newest_only, skipped = {}, {}, set(), 0
    for path in skill_files():
        for number, info, text in blocks(path):
            where = f"{name_of(path)}:{number}"
            if not info.startswith("hcl"):
                continue
            tag = info[3:].strip()
            if tag not in ("", "5.x", "wrong", "other"):
                problem(where, f"unknown kind of example: {info}")
                continue
            done = run("terraform", "fmt", "-", input=text + "\n")
            if done.returncode or done.stdout.rstrip() != text.rstrip():
                problem(where, "isn't valid or isn't formatted (terraform fmt)")
                continue
            if tag in ("wrong", "other"):
                skipped += 1
                continue
            name = f"example_{len(modules)}"
            if (module := as_module(name, text)) is None:
                problem(where, "isn't about this module; mark it with `hcl other`")
                continue
            modules[name], places[name] = module, where
            if tag == "5.x":
                newest_only.add(name)
    if not modules:
        problem("skill/", "has no examples")
        return "0 examples"
    with tempfile.TemporaryDirectory() as directory:
        folders, error = render(modules, Path(directory).resolve())
        if error:
            for name, where in places.items():
                error = re.sub(rf"\b{name}\b", where, error)
            problem("examples", f"Terraform can't render them:\n{error[:3000]}")
        for name, folder in folders.items():
            if name not in newest_only:
                for setting in missing_service(service_names((folder / "fluent-bit.yaml").read_text())):
                    problem(places[name], f"`{setting}` isn't a service setting in {IMAGES[0]}; if only the newest version has it, mark the example with `hcl 5.x`")

        def one(name, image, config):
            running, log = start(image, folders[name], config)
            reason = "" if running else "Fluent Bit stopped. "
            if not running or errors(log):
                lines = errors(log) or log.splitlines()[-5:]
                problem(places[name], f"{reason}[{image}, {config}]\n    " + "\n    ".join(lines[:5]))

        in_parallel(
            one,
            [
                (name, image, config)
                for name, folder in folders.items()
                for image in (IMAGES[1:] if name in newest_only else IMAGES)
                for config in ("fluent-bit.yaml", "fluent-bit.conf")
                if (folder / config).exists()
            ],
        )
    return f"{len(modules)} examples started, {skipped} not (wrong or other)"


# --- warnings ----------------------------------------------------------------


def records(log):
    found = []
    for line in log.splitlines():
        if line.startswith("{"):
            try:
                found.append(json.loads(line))
            except ValueError:
                pass
    return found


def comparable(items, keep_date):
    """Without their order: outputs run side by side, so theirs is a matter of chance."""
    return sorted(json.dumps(i if keep_date else {k: v for k, v in i.items() if k != "date"}, sort_keys=True) for i in items)


def check_warnings():
    cases = {c["id"]: c for c in tomllib.loads(WARNINGS.read_text())["case"]}
    for case in cases.values():
        path = SKILL / ("SKILL.md" if case["file"] == "SKILL.md" else f"references/{case['file']}")
        text = path.read_text() if path.is_file() else ""
        for word in case["mentions"]:
            if word not in text:
                problem(case["file"], f"doesn't mention {word} (warning {case['id']})")
    check_cases(cases)
    return f"{len(cases)} warnings"


def check_cases(cases):
    """Does Fluent Bit really do what each case says?"""
    source = '\ninputs = [{\n  name = "tail"\n  extra_properties = [\n    { key = "path", value = "/case/input.log" },\n    { key = "read_from_head", value = "true" },\n%s  ]\n}]\n'
    modules = {}
    for name, case in cases.items():
        # Nothing also comes out when Fluent Bit reads nothing.
        if [] in (part.get("records") for part in (case, case.get("old", {}), case.get("new", {}))):
            problem(f"warning {name}", "needs at least one record; let another output or line show that Fluent Bit reads the input")
        parser = '    { key = "parser", value = "json" },\n' if case.get("json") else ""
        text = case["config"]
        if parser and not re.search(r"^parsers\s*=", text, re.M):
            text += '\nparsers = [{ name = "json", format = "json" }]\n'
        if not re.search(r"^service\s*=", text, re.M):
            text += '\nservice = { flush = "1", grace = 1 }\n'
        target = '\noutputs_ = [{ name = "stdout", extra_properties = [{ key = "format", value = "json_lines" }] }]\n'
        modules[name] = as_module(name, text, source % parser, target)
    with tempfile.TemporaryDirectory() as directory:
        folders, error = render(modules, Path(directory).resolve())
        if error:
            problem("warnings.toml", f"Terraform can't render the cases:\n{error[:3000]}")
        for name, folder in folders.items():
            write(folder / "input.log", cases[name].get("input", "") * cases[name].get("repeat", 1))

        def one(name, image):
            case = cases[name]
            which = "old" if image == IMAGES[0] else "new"
            want = case | case.get(which, {})
            expected = want.get("records")
            running, log = start(
                image,
                folders[name],
                "fluent-bit.yaml",
                seconds=want.get("seconds", 4),
                enough=lambda text: bool(expected) and len(records(text)) >= len(expected),
            )
            where = f"warning {name} [{image}]"
            if running != want.get("starts", True):
                problem(where, "Fluent Bit " + ("keeps running" if running else "stopped:\n    " + "\n    ".join(log.splitlines()[-5:])))
            if expected is not None:
                keep = any("date" in r for r in expected)
                got = comparable(records(log), keep)
                if got != comparable(expected, keep):
                    problem(where, f"the records are {got[:5]}, not {comparable(expected, keep)[:5]}")
            messages = "\n".join(line for line in log.splitlines() if re.search(r"\[ ?(error|warn)\]", line))
            pattern = want.get("log")
            if pattern and not re.search(pattern, messages):
                problem(where, f"doesn't log {pattern!r}, but:\n    {messages[:600]}")
            if pattern == "" and messages:
                problem(where, f"should log nothing, but:\n    {messages[:600]}")

        in_parallel(one, [(name, image) for name in folders for image in IMAGES])


# --- trial -------------------------------------------------------------------


def section(config, name):
    """The lines under `name`, up to the next key that isn't indented further."""
    found = re.search(rf"(?ms)^( *){name}:\n(.*?)(?=^(?!\1 )|\Z)", config)
    return found[2] if found else ""


def plugins(config, name):
    """The inputs or outputs in `config`: (plugin, its lines)."""
    blocks = re.split(r"(?mi)^(?=    - name: )", section(config, name))[1:]
    return [(re.match(r"    - name: [\"']?([\w-]+)", block, re.I)[1].lower(), block) for block in blocks]


def to_files(config):
    """Let every output write to /out/<plugin>-<n>, so its records can be read."""
    head = config.partition("\n  outputs:\n")[0]
    out, count = [], {}
    for plugin, block in plugins(config, "outputs"):
        count[plugin] = count.get(plugin, 0) + 1
        lines, keep = [], False
        for line in block.splitlines()[1:]:
            if re.match(r"      \S", line):
                keep = bool(re.match(r"      (match|match_regex|alias|processors):", line, re.I))
            if keep:
                lines.append(line)
        file = f"{plugin}-{count[plugin]}"
        out += ["    - name: file", "      path: /out", f"      file: {file}", *lines]
    return head + "\n  outputs:\n" + "\n".join(out) + "\n"


# Output settings of the plugins in the tasks that leave out fields or rename them.
# `provider` of datadog isn't one: it turns fields into tags.
INCOMPLETE = ("log_key", "body_key", "headers_key", "replace_dots")
# Those that replace the index, log group, log stream or host of the task.
ELSEWHERE = ("logstash_format", "log_group_template", "log_stream_template", "endpoint")


def used(config, names):
    """The output settings in `config` with one of these names. A file as
    destination would hide what they do."""
    found = re.findall(rf"(?mi)^      ({'|'.join(names)}): (.+)$", config.partition("\n  outputs:\n")[2])
    # These two are on or off. The others hold text, such as a field called "false".
    return sorted({name.lower() for name, text in found if name.lower() not in ("replace_dots", "logstash_format") or value(text) != "false"})


def compare(text, expected):
    """What such a file contains and what it should, to compare: `tag: [time, {…}]`.
    The time counts when `expected` has it, as `date`. A field called `date` in
    a record is something else."""
    timed = any("date" in record for record in expected)
    found = re.findall(r"(?m)^.*?: \[(\d+)\.\d+, (\{.*\})\]$", text)
    got = [(int(time) if timed else None, json.loads(record)) for time, record in found]
    want = [(record.get("date"), {k: v for k, v in record.items() if k != "date"}) for record in expected]
    return tuple(
        comparable([[time, {k: v.rstrip("\n") if isinstance(v, str) else v for k, v in record.items()}] for time, record in side], True)
        for side in (got, want)
    )


def has(config, pattern, indent):
    """Is there a line `key: value` like this? Capitals only count in the value."""
    key, _, value = pattern.partition(": ")
    return re.search(rf"^{indent}(?i:{re.escape(key)}): {value}[\"']?$", config, re.M)


def reads(task):
    """The line with which an input reads the log file of the task."""
    return rf'(?m)^      (?i:path): "?{re.escape(task["path"])}\*?"?$'


def missing_lines(config, task):
    """What the task needs and `config` doesn't have in the right place. Fluent Bit
    ignores a setting in another place, such as `storage.type` in the service."""
    places = [("the service", section(config, "service"), "  ", task.get("service", []))]
    if "tail" in task:
        inputs = [block for _, block in plugins(config, "inputs") if re.search(reads(task), block)]
        places += [(f"the input for {task['path']}", block, "      ", task["tail"]) for block in inputs]
        if not inputs:
            return [f"no input reads {task['path']}"]
    # Each output on its own, because the records of one plugin are added up.
    places += [(f"the {plugin} output", block, "      ", task["outputs"].get(plugin, [])) for plugin, block in plugins(config, "outputs")]
    return [f"{place} has nothing like {pattern!r}" for place, text, indent, patterns in places for pattern in patterns if not has(text, pattern, indent)]


def for_test(config, task):
    """Read the task's own log lines, from the start, and keep no state."""
    config = re.sub(r"(?mi)^\s+(db\S*|read_from_head|(emitter_)?storage\.\S+): .*\n", "", config)
    if "path" in task:
        config = re.sub(reads(task), "      path: /case/input.log\n      read_from_head: true", config)
    if "tag" in task:  # the input comes from FireLens, so the answer has none
        source = f"  inputs:\n    - name: tail\n      tag: {task['tag']}\n      path: /case/input.log\n      read_from_head: true\n      parser: test_json\n"
        config = config.replace("pipeline:\n", "pipeline:\n" + source, 1)
        parser = "  - name: test_json\n    format: json\n"
        config = config.replace("\nparsers:\n", "\nparsers:\n" + parser, 1) if "\nparsers:\n" in config else f"parsers:\n{parser}{config}"
    return config


def grade(directory):
    tasks = [t for t in tomllib.loads(TRIAL.read_text())["task"] if t["kind"] == "configure"]
    failed = set()

    def one(task):
        def wrong(what):
            failed.add(task["id"])
            problem(f"task {task['id']}", what)

        path = Path(directory) / f"{task['id']}.hcl"
        module = as_module("answer", path.read_text()) if path.is_file() else None
        if module is None:
            return wrong(f"no module block in {path}")
        with tempfile.TemporaryDirectory() as temporary:
            folders, error = render({"answer": module}, Path(temporary).resolve())
            if error:
                return wrong(f"Terraform can't render it:\n{error[:1500]}")
            folder = folders["answer"]
            config = (folder / "fluent-bit.yaml").read_text()
            for what in missing_lines(config, task):
                wrong(what)
            for name in missing_service(service_names(config)):
                wrong(f"`{name}` isn't a service setting in {IMAGES[0]}")
            for name in used(config, INCOMPLETE):
                wrong(f"`{name}` changes the records on their way out of Fluent Bit")
            for name in used(config, ELSEWHERE):
                wrong(f"`{name}` sends the records somewhere else")
            file = "fluent-bit.yaml"
            if "tag" in task:
                if "\n  inputs:\n" in config:
                    wrong("has an input, while FireLens adds that itself")
                if (folder / "fluent-bit.conf").exists():
                    file = "fluent-bit.conf"
                else:
                    wrong("has no classic files, and FireLens can't load YAML")
            running, log = start(IMAGES[0], folder, file)
            if not running or errors(log):
                wrong("doesn't start without errors or warnings:\n    " + "\n    ".join((errors(log) or log.splitlines())[-5:]))
            # Again, with the task's own log lines, and files as destinations.
            write(folder / "test.yaml", for_test(to_files(config), task))
            write(folder / "input.log", task["input"])
            out = folder / "out"
            out.mkdir()
            out.chmod(0o777)
            start(IMAGES[0], folder, "test.yaml", seconds=6, writable=out)
            for plugin, expected in task["records"].items():
                text = "".join(p.read_text() for p in sorted(out.glob(f"{plugin}-*")))
                got, want = compare(text, expected)
                if got != want:
                    wrong(f"{plugin} got {got}, not {want}")
            # Another output is fine for lines that aren't in the task, such as broken JSON.
            others = {p.name.rpartition("-")[0] for p in out.iterdir() if p.stat().st_size}
            for plugin in sorted(others - task["records"].keys() - {"null"}):
                wrong(f"also sends records to {plugin}")

    in_parallel(one, [(task,) for task in tasks])
    return f"{len(tasks) - len(failed)} of {len(tasks)} configurations are right"


CHECKS = {
    "files": check_files,
    "interface": check_interface,
    "coverage": check_coverage,
    "tables": check_tables,
    "examples": check_examples,
    "warnings": check_warnings,
}


def main(arguments):
    if arguments[:1] == ["trial"] and len(arguments) == 2:
        print(f"trial: {grade(arguments[1])}")
    elif unknown := set(arguments) - CHECKS.keys():
        sys.exit(f"unknown check: {', '.join(sorted(unknown))}. Choose from: {', '.join(CHECKS)}, trial <directory>")
    else:
        for name in arguments or CHECKS:
            before = len(problems)
            print(f"{name}: {CHECKS[name]()}, {len(problems) - before} problems", flush=True)
    if problems:
        print("\n" + "\n".join(f"FAIL {p}" for p in problems))
        sys.exit(1)
    print("PASS")


if __name__ == "__main__":
    main(sys.argv[1:])
