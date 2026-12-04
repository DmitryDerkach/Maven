#!/usr/bin/env bash
# 2026: one-command run of the Maven multi-module lesson (Linux, macOS, Git Bash on Windows). Needs JDK 11+.
#   ./run.sh                the same as ./run.sh build
#   ./run.sh build          mvn clean package of all modules (database -> service -> web), then look inside
#                           what Maven built: the "thin" jar + lib/, the "fat" jar-with-dependencies and web.war
#   ./run.sh web            build web.war, (re)start Tomcat 9 in Docker, call the pages with curl and leave
#                           Tomcat running: open http://localhost:8082/ in a browser
#   ./run.sh release-demo   mvn release:prepare in a throw-away clone (target/release-demo): the commits, the tag
#                           and the files the release plugin makes. GitHub is not touched (pushChanges=false)
#   ./run.sh test           JUnit tests of all modules (the servlet runs on an embedded Tomcat, no Docker)
#   ./run.sh stop           stop and remove the Tomcat container
# Only "web" needs Docker. TOMCAT_PORT=8090 ./run.sh web uses another port if 8082 is taken.
set -euo pipefail
cd "$(dirname "$0")"

PORT="${TOMCAT_PORT:-8082}"
JAVA="${JAVA_HOME:+$JAVA_HOME/bin/}java"
JAR="${JAVA_HOME:+$JAVA_HOME/bin/}jar"
VERSION=""

# Git Bash would rewrite container paths into Windows paths; docker commands only
docker_cmd() { MSYS_NO_PATHCONV=1 docker "$@"; }

title() { printf '\n\033[1;36m== %s ==\033[0m\n' "$*"; }
note() { printf '\033[0;33m%s\033[0m\n' "$*"; }

# the project version from Root/pom.xml (the first <version> after <artifactId>Root</artifactId>)
read_version() {
  VERSION="$(sed -n '/<artifactId>Root<\/artifactId>/{n;s/.*<version>\(.*\)<\/version>.*/\1/p;q}' Root/pom.xml)"
}

# META-INF/MANIFEST.MF of a jar, read with the JDK's jar tool (no unzip needed)
manifest() {
  local file tmp
  file="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
  tmp="$(mktemp -d)"
  (cd "$tmp" && "$JAR" xf "$file" META-INF/MANIFEST.MF && tr -d '\r' < META-INF/MANIFEST.MF)
  rm -rf "$tmp"
}

build() {
  read_version
  title "cd Root && ./mvnw clean package   (the reactor builds every module of Root/pom.xml in dependency order)"
  local log=Root/target-build.log
  # the full log goes to a file; here only the lines that show the order: modules, plugin goals, tests, summary
  if ! (cd Root && ./mvnw -B clean package) > "$log" 2>&1; then
    cat "$log"
    rm -f "$log"
    exit 1
  fi
  grep -E 'Reactor Build Order|^\[INFO\] (Root|database|service|web Maven Webapp) *(\[|$)|--- .* @ |Building (Root|database|service|web)|Tests run: [0-9]+, F.* -- in|Reactor Summary|SUCCESS \[|BUILD' "$log" \
    | sed -e 's/^\[INFO\] //' -e 's/ *\[[0-9]\/4\]$//' || true
  mkdir -p Root/target && mv "$log" Root/target/build.log

  local thin="Root/service/target/service-$VERSION.jar"
  local fat="Root/service/target/service-$VERSION-jar-with-dependencies.jar"

  title "Thin jar: $thin - only the classes of the service module"
  "$JAR" tf "$thin" | grep -v '/$'
  title "Its META-INF/MANIFEST.MF: Main-Class for java -jar, Class-Path for the jars of other modules"
  manifest "$thin"
  title "ls Root/service/target/lib   (maven-dependency-plugin copied the runtime dependencies here)"
  ls Root/service/target/lib
  title "java -jar $thin"
  "$JAVA" -jar "$thin"

  title "The same thin jar without lib/ next to it: the database module is missing"
  local alone=Root/service/target/thin-jar-alone
  rm -rf "$alone" && mkdir -p "$alone" && cp "$thin" "$alone/"
  set +e
  "$JAVA" -jar "$alone/service-$VERSION.jar" 2>&1 | head -n 2
  local code=${PIPESTATUS[0]}
  set -e
  note "(exit code $code - expected: java finds UserService in the jar, but UserDao is in database-$VERSION.jar)"

  title "Fat jar: $fat - the classes of service AND database in one file"
  "$JAR" tf "$fat" | grep -v '/$'
  title "Its META-INF/MANIFEST.MF: no Class-Path - nothing is needed next to it"
  manifest "$fat"
  title "java -jar $fat"
  "$JAVA" -jar "$fat"

  title "Root/web/target/web.war - the web application: the jars of service and database are in WEB-INF/lib"
  "$JAR" tf Root/web/target/web.war | grep -v '/$'
  title "Done. ./run.sh web runs web.war in Tomcat 9, ./run.sh release-demo shows maven-release-plugin"
}

web() {
  (cd Root && ./mvnw -B -q package -DskipTests)
  docker_cmd compose up -d --force-recreate --wait
  local url="http://localhost:$PORT"
  title "curl $url/   (index.jsp)"
  curl -sS "$url/"
  title "curl $url/user?id=1   (UserServlet, web.xml maps it to /user)"
  curl -sS "$url/user?id=1"
  title "curl -s -o /dev/null -w '%{http_code}' $url/user?id=abc   (not a number)"
  curl -sS -o /dev/null -w '%{http_code}\n' "$url/user?id=abc"
  title "Tomcat log: the application was deployed"
  docker_cmd compose logs --no-log-prefix tomcat | grep -E 'Deployment of web application directory' || true
  title "Tomcat is running: open $url/ in a browser (./run.sh stop stops it)"
}

# the changed lines of "git diff A B", each file introduced by "# <file>". --ignore-cr-at-eol: on Windows
# the release plugin writes the poms back with CRLF, and every line would look changed
show_changes() {
  git diff --ignore-cr-at-eol -U0 "$1" "$2" | grep -E '^(\+\+\+ b/|[-+] )' | sed 's|^+++ b/|  # |' || true
}

release_demo() {
  if ! git rev-parse --git-dir > /dev/null 2>&1; then
    echo "release-demo needs a git clone of the repository (git clone https://github.com/DmitryDerkach/Maven.git)" >&2
    exit 1
  fi
  local demo=Root/target/release-demo
  rm -rf "$demo"
  mkdir -p Root/target
  title "git clone . $demo   (a throw-away copy: the release plugin commits and tags only there)"
  # autocrlf=false already at checkout: with core.autocrlf=true (the Git for Windows default) the files would
  # get CRLF and look modified - and release:prepare refuses to release a working copy with local modifications
  git clone -q -c core.autocrlf=false . "$demo"
  note "(only committed changes are in the copy)"
  cd "$demo"
  git config user.name "Release Demo"
  git config user.email "release-demo@example.com"
  read_version
  title "Before: version $VERSION, the last commits and tags"
  git log --oneline --decorate -3

  title "cd Root && ./mvnw -B release:prepare -DpushChanges=false"
  local log=release-prepare.log
  if ! (cd Root && ./mvnw -B release:prepare -DpushChanges=false) > "$log" 2>&1; then
    cat "$log"
    exit 1
  fi
  # the plugin's own steps; the nested "[INFO] [INFO]" lines are the build it runs (clean verify) - shown briefly
  grep -E 'starting prepare goal|\[prepare\]|Transforming|Executing goals|\[INFO\] \[INFO\] (Building (Root|database|service|web)|Tests run: [0-9]+, F.* -- in|BUILD)|Tagging|BUILD' "$log" \
    | sed -e 's/^\[INFO\] //' -e 's/ *\[[0-9]\/4\]$//' || true

  title "After: two new commits and a new tag"
  git log --oneline --decorate -4
  title "Commit 1 - the release: versions without -SNAPSHOT (git diff HEAD~2 HEAD~1)"
  git diff --ignore-cr-at-eol --stat HEAD~2 HEAD~1
  show_changes HEAD~2 HEAD~1
  title "Commit 2 - the next development version (git diff HEAD~1 HEAD)"
  show_changes HEAD~1 HEAD
  title "The tag points at the release commit: git show --no-patch $(git describe --tags --abbrev=0 HEAD~1)"
  git show --no-patch --format='commit %h %s' "$(git describe --tags --abbrev=0 HEAD~1)"
  title "Working files of the plugin (not committed: Root/.gitignore lists them)"
  (cd Root && ls release.properties ./*.releaseBackup ./*/*.releaseBackup && grep -E '^(completedPhase|scm.tag)=' release.properties)
  title "./mvnw release:clean removes them (release:perform would build, deploy and remove them too)"
  (cd Root && ./mvnw -B -q release:clean && ls release.properties 2>/dev/null || echo "release.properties: removed")
  title "Done. In 2021 the same plugin made tag Root-0.0.1 and the commit '[maven-release-plugin] prepare for next development iteration'"
}

case "${1:-build}" in
  build)        build ;;
  web)          web ;;
  release-demo) release_demo ;;
  test)         (cd Root && ./mvnw -B test) ;;
  stop)         docker_cmd compose down ;;
  *)
    echo "Unknown command: $1 (expected: build, web, release-demo, test, stop)" >&2
    exit 1
    ;;
esac
