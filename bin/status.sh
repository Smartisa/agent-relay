#!/usr/bin/env bash

set -u

deep=false
case "${1:-}" in
  '') ;;
  --deep) deep=true ;;
  *) echo "Usage: status.sh [--deep]" >&2; exit 64 ;;
esac

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repo_dir=$(CDPATH= cd -- "$script_dir/.." && pwd)
config_file="$repo_dir/config/agents.json"
if [ ! -f "$config_file" ]; then
  config_file="$repo_dir/config/agents.example.json"
fi
if [ ! -f "$config_file" ]; then
  echo "Agent configuration not found." >&2
  exit 78
fi

python_cmd=${AGENT_RELAY_PYTHON:-}
if [ -z "$python_cmd" ]; then
  if command -v python3 >/dev/null 2>&1; then
    python_cmd=python3
  elif command -v python >/dev/null 2>&1; then
    python_cmd=python
  else
    echo "Python 3 is required to read agent configuration." >&2
    exit 69
  fi
fi
if ! "$python_cmd" -c 'import sys; raise SystemExit(0 if sys.version_info[0] == 3 else 1)' >/dev/null 2>&1; then
  echo "A working Python 3 interpreter is required." >&2
  exit 69
fi

agents_file=$(mktemp "${TMPDIR:-/tmp}/agent-relay-status.XXXXXX") || exit 73
trap 'rm -f "$agents_file"' EXIT HUP INT TERM
if ! "$python_cmd" - "$config_file" >"$agents_file" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    agents = json.load(handle).get("agents", {})
for name in sorted(agents):
    entry = agents[name]
    print("\t".join((name, str(entry.get("cli", "")), str(entry.get("health_model", "MODEL_NAME")))))
PY
then
  echo "Invalid agent configuration: $config_file" >&2
  exit 78
fi

relay_home=${AGENT_RELAY_HOME:-"$HOME/.agent-relay"}
mkdir -p "$relay_home/tasks" "$relay_home/outbox"

echo "Agent status:"
while IFS="$(printf '\t')" read -r name cli health_model; do
  if [ -n "$cli" ]; then
    configured=yes
  else
    configured=no
  fi
  if [ -n "$cli" ] && command -v "$cli" >/dev/null 2>&1; then
    cli_status=yes
  else
    cli_status=no
  fi
  printf '  %s: configured=%s, cli_in_path=%s\n' "$name" "$configured" "$cli_status"

  if [ "$deep" = true ]; then
    probe_id="health-${name}-$$"
    probe_task="$relay_home/tasks/$probe_id.md"
    printf 'Reply with exactly: OK\n' >"$probe_task"
    set +e
    "$script_dir/dispatch.sh" "$probe_id" "$name" "$health_model" plan "$repo_dir" >/dev/null 2>&1
    probe_rc=$?
    set -e
    if [ "$probe_rc" -eq 0 ]; then
      printf '    deep_health=ok\n'
    else
      printf '    deep_health=failed (rc=%s)\n' "$probe_rc"
    fi
    rm -f "$probe_task" "$relay_home/outbox/$probe_id.result.md" \
      "$relay_home/outbox/$probe_id.log" "$relay_home/outbox/$probe_id.EXIT" \
      "$relay_home/outbox/$probe_id.DONE" "$relay_home/outbox/$probe_id.FAILED" \
      "$relay_home/outbox/$probe_id.diff"
  fi
done <"$agents_file"

completed=0
failed=0
elapsed=0
found=false
for exit_record in "$relay_home"/outbox/*.EXIT; do
  [ -e "$exit_record" ] || continue
  found=true
  record_rc=$(awk -F= '$1 == "rc" { print $2; exit }' "$exit_record")
  record_elapsed=$(awk -F= '$1 == "elapsed_seconds" { print $2; exit }' "$exit_record")
  case "$record_rc" in
    0) completed=$((completed + 1)) ;;
    *) failed=$((failed + 1)) ;;
  esac
  case "$record_elapsed" in
    ''|*[!0-9]*) ;;
    *) elapsed=$((elapsed + record_elapsed)) ;;
  esac
done

if [ "$found" = false ]; then
  completed=0
  failed=0
  elapsed=0
fi
printf 'Local totals: completed=%s, failed=%s, elapsed_seconds=%s\n' "$completed" "$failed" "$elapsed"
echo "Most subscription-based CLIs cannot report exact remaining quota; this command reports health plus local cumulative usage only."
