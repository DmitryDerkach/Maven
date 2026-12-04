"""2026: records everything the "Maven under the hood" page shows, from this commit's code, into site/captures.js.

  python3 site/capture.py      (from the repository root; needs JDK 11+, Docker and git; ~2 minutes)

What it does, in order:
  1. ./run.sh build         - mvn clean package of all modules; the Maven log is parsed into "which plugin goal ran
                              for which module, in which order"; the jars and the war are opened (zipfile) and
                              the thin jar, the thin jar without lib/ and the fat jar are started with java -jar
  2. ./run.sh web           - Tomcat 9 with web.war; three requests are sent through a raw socket, so the page shows
                              the real bytes of each request and response; then ./run.sh stop
  3. ./run.sh release-demo  - maven-release-plugin in a throw-away clone; its log, commits, diffs and tag are read
  4. git log of 2021        - the five commits of 2021 and the release.properties that was committed back then
Nothing is published from here: the CI job "pages" runs this script and deploys site/index.html + site/captures.js.
"""
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import zipfile
from datetime import datetime, timezone

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ANSI = re.compile(r"\x1b\[[0-9;]*m")
PORT = int(os.environ.get("TOMCAT_PORT", "8082"))


def bash():
    # Git Bash on Windows (a plain "bash" there may be WSL), bash everywhere else
    for candidate in (r"C:\Program Files\Git\bin\bash.exe", r"C:\Programming\Git\bin\bash.exe"):
        if os.name == "nt" and os.path.exists(candidate):
            return candidate
    return "bash"


def run(args, cwd=ROOT, check=True):
    result = subprocess.run(args, cwd=cwd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    if check and result.returncode != 0:
        sys.stderr.write(result.stdout + result.stderr)
        raise SystemExit(f"failed: {' '.join(args)} (exit {result.returncode})")
    return result


def run_sh(mode):
    print(f"./run.sh {mode}", flush=True)
    return ANSI.sub("", run([bash(), "./run.sh", mode]).stdout)


def git(*args, cwd=ROOT, check=True):
    return run(["git", *args], cwd=cwd, check=check).stdout


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return f.read().replace("\r\n", "\n")


def project_version():
    pom = read("Root/pom.xml")
    return re.search(r"<artifactId>Root</artifactId>\s*<version>([^<]+)</version>", pom).group(1)


# ---------------------------------------------------------------- 1. the build

GOAL = re.compile(r"^\[INFO\] --- (\S+?):(\S+?):(\S+) \((\S+)\) @ (\S+) ---$")
TESTS = re.compile(r"^\[INFO\] Tests run: (\d+), Failures: (\d+), Errors: (\d+), Skipped: (\d+), Time elapsed: (\S+ s) -- in (\S+)$")
SUMMARY = re.compile(r"^\[INFO\] (Root|database|service|web Maven Webapp) \.+ (SUCCESS|FAILURE) \[ *(\S+ s)\]$")
MODULE_NAMES = {"web Maven Webapp": "web"}


def parse_build_log(text):
    order, goals, tests, times = [], [], {}, {}
    for line in text.splitlines():
        m = re.match(r"^\[INFO\] Building (Root|database|service|web Maven Webapp) \S+ +\[\d/\d\]$", line)
        if m:
            order.append(MODULE_NAMES.get(m.group(1), m.group(1)))
        m = GOAL.match(line)
        if m:
            plugin, version, goal, execution, module = m.groups()
            goals.append({"module": module, "plugin": plugin, "version": version, "goal": goal, "execution": execution})
        m = TESTS.match(line)
        if m and goals:
            run_, failures, errors, skipped, elapsed, cls = m.groups()
            tests[goals[-1]["module"]] = {"class": cls, "run": int(run_), "failures": int(failures),
                                         "errors": int(errors), "elapsed": elapsed}
        m = SUMMARY.match(line)
        if m:
            times[MODULE_NAMES.get(m.group(1), m.group(1))] = m.group(3)
    lines = [re.sub(r" +\[\d/\d\]$", "", l[7:] if l.startswith("[INFO] ") else l) for l in text.splitlines()
             if re.search(r"Reactor Build Order|^\[INFO\] (Root|database|service|web Maven Webapp) +\[(pom|jar|war)\]$|"
                          r"--- .* @ |Building (Root|database|service|web Maven Webapp) |Tests run: \d+, F.* -- in|"
                          r"Reactor Summary|SUCCESS \[|BUILD SUCCESS", l)]
    return {"order": order, "goals": goals, "tests": tests, "times": times, "lines": lines}


def archive(path):
    full = os.path.join(ROOT, path)
    with zipfile.ZipFile(full) as z:
        entries = [i.filename for i in z.infolist() if not i.filename.endswith("/")]
        manifest = z.read("META-INF/MANIFEST.MF").decode("utf-8").replace("\r\n", "\n").strip()
    return {"path": path, "size": os.path.getsize(full), "entries": entries, "manifest": manifest}


def java_jar(jar, cwd):
    java = shutil.which("java")
    result = subprocess.run([java, "-jar", jar], cwd=os.path.join(ROOT, cwd), capture_output=True, text=True)
    output = (result.stdout + result.stderr).replace("\r\n", "\n").rstrip("\n").splitlines()
    return {"command": f"java -jar {jar}", "cwd": cwd, "exit": result.returncode, "output": output[:4]}


def capture_build(version):
    run_sh("build")
    build = parse_build_log(read("Root/target/build.log"))
    thin = f"Root/service/target/service-{version}.jar"
    fat = f"Root/service/target/service-{version}-jar-with-dependencies.jar"
    artifacts = {
        "database": archive(f"Root/database/target/database-{version}.jar"),
        "thin": archive(thin),
        "lib": sorted(os.listdir(os.path.join(ROOT, "Root/service/target/lib"))),
        "fat": archive(fat),
        "war": archive("Root/web/target/web.war"),
    }
    alone = os.path.join(ROOT, "Root/service/target/thin-jar-alone")
    shutil.rmtree(alone, ignore_errors=True)
    os.makedirs(alone)
    shutil.copy(os.path.join(ROOT, thin), alone)
    runs = {
        "thin": java_jar(f"service-{version}.jar", "Root/service/target"),
        "alone": java_jar(f"service-{version}.jar", "Root/service/target/thin-jar-alone"),
        "fat": java_jar(f"service-{version}-jar-with-dependencies.jar", "Root/service/target"),
    }
    return build, artifacts, runs


# ---------------------------------------------------------------- 2. Tomcat

def http(path):
    request = (f"GET {path} HTTP/1.1\r\nHost: localhost:{PORT}\r\nUser-Agent: capture.py\r\n"
               "Accept: */*\r\nConnection: close\r\n\r\n")
    with socket.create_connection(("localhost", PORT), timeout=10) as s:
        s.sendall(request.encode("ascii"))
        data = b""
        while True:
            chunk = s.recv(65536)
            if not chunk:
                break
            data += chunk
    response = data.decode("utf-8", errors="replace")
    # the Date header changes on every request: keep it, it is part of the real answer
    return {"path": path, "request": request, "response": response}


def capture_tomcat():
    run_sh("web")
    try:
        exchanges = [http("/"), http("/user?id=1"), http("/user?id=abc")]
        logs = ANSI.sub("", run(["docker", "compose", "logs", "--no-log-prefix", "tomcat"]).stdout)
        deploy = [l for l in logs.splitlines() if "Deployment of web application directory" in l]
    finally:
        run_sh("stop")
    return {"exchanges": exchanges, "deploy": deploy}


# ---------------------------------------------------------------- 3. release demo

def capture_release():
    out = run_sh("release-demo")
    demo = os.path.join(ROOT, "Root/target/release-demo")
    with open(os.path.join(demo, "release-prepare.log"), encoding="utf-8", errors="replace") as f:
        log = f.read().replace("\r\n", "\n")
    phases = re.search(r"composed of \d+ phases: (.*)", log).group(1).split(", ")
    steps = []
    for line in log.splitlines():
        line = line[7:] if line.startswith("[INFO] ") else line
        if re.match(r"(\[prepare\]|Transforming|Executing goals|Tagging|\[INFO\] (Building (Root|database|service|web)|"
                    r"Tests run: \d+, F.* -- in|BUILD))", line):
            line = re.sub(r" +\[\d/\d\]$", "", line)
            steps.append(line.replace("[INFO] ", "  ", 1) if line.startswith("[INFO] ") else line)
    commits = []
    for ref in ("HEAD~1", "HEAD"):
        commits.append({
            "subject": git("log", "-1", "--format=%s", ref, cwd=demo).strip(),
            "hash": git("log", "-1", "--format=%h", ref, cwd=demo).strip(),
            "author": git("log", "-1", "--format=%an <%ae>", ref, cwd=demo).strip(),
            "stat": git("diff", "--ignore-cr-at-eol", "--stat", f"{ref}~1", ref, cwd=demo).rstrip(),
            "diff": git("diff", "--ignore-cr-at-eol", "-U1", f"{ref}~1", ref, cwd=demo).replace("\r", ""),
        })
    tag = git("describe", "--tags", "--abbrev=0", "HEAD~1", cwd=demo).strip()
    return {
        "phases": phases,
        "steps": steps,
        "commits": commits,
        "tag": tag,
        "tagObject": git("cat-file", "-p", tag, cwd=demo).strip(),
        "logAfter": git("log", "--oneline", "--decorate", "-3", cwd=demo).strip().splitlines(),
        "cleaned": "release.properties: removed" in out,
    }


# ---------------------------------------------------------------- 4. 2021

def capture_2021():
    last = "90749f4"
    if run(["git", "cat-file", "-e", last + "^{commit}"], check=False).returncode != 0:
        print("2021 commits not in this clone (shallow?) - skipped", flush=True)
        return None
    commits = []
    for line in git("log", "--reverse", "--format=%h%x09%ad%x09%an%x09%s", "--date=format:%Y-%m-%d %H:%M", last).splitlines():
        h, date, author, subject = line.split("\t")
        files = git("show", "--name-status", "--format=", h).split("\n")
        files = [f.replace("\t", " ") for f in files if f]
        commits.append({"hash": h, "date": date, "author": author, "subject": subject, "files": files})
    props_old = git("show", "afa93fd:Root/release.properties")
    props_new = git("show", "89ba047:Root/release.properties")
    phase = lambda p: re.search(r"^completedPhase=(.*)$", p, re.M).group(1)
    stamp = lambda p: re.search(r"^#(\w{3} \w{3} .*)$", p, re.M).group(1)
    # the tagger's e-mail is not needed on the page: name and date only
    tag = re.sub(r" <[^>]*>", "", git("cat-file", "-p", "Root-0.0.1", check=False).strip())
    return {
        "commits": commits,
        "properties": [{"commit": "afa93fd", "written": stamp(props_old), "completedPhase": phase(props_old)},
                       {"commit": "89ba047", "written": stamp(props_new), "completedPhase": phase(props_new)}],
        "propertiesText": props_new.strip(),
        "tag": tag,
    }


def main():
    version = project_version()
    build, artifacts, runs = capture_build(version)
    tomcat = capture_tomcat()
    release = capture_release()
    history = capture_2021()
    java_version = run([shutil.which("java"), "-version"]).stderr.splitlines()[0]
    data = {
        "generated": datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC"),
        "commit": git("rev-parse", "--short", "HEAD").strip(),
        "java": java_version,
        "maven": re.search(r"apache-maven-([\d.]+)-bin", read("Root/.mvn/wrapper/maven-wrapper.properties")).group(1),
        "version": version,
        "poms": {m: read(p) for m, p in (("Root", "Root/pom.xml"), ("database", "Root/database/pom.xml"),
                                          ("service", "Root/service/pom.xml"), ("web", "Root/web/pom.xml"))},
        "build": build,
        "artifacts": artifacts,
        "runs": runs,
        "tomcat": tomcat,
        "release": release,
        "history2021": history,
    }
    out = os.path.join(ROOT, "site", "captures.js")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write("// generated by site/capture.py - do not edit by hand\n")
        f.write("window.CAPTURES = " + json.dumps(data, ensure_ascii=False, indent=1) + ";\n")
    print(f"wrote {out}", flush=True)


if __name__ == "__main__":
    main()
