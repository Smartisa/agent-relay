#!/usr/bin/env bash

set -u

usage() {
  echo "Usage: dispatch.sh <TASK_ID> <agent> <model> <plan|execute> <workdir>" >&2
}

if [ "$#" -ne 5 ]; then
  usage
  exit 64
fi

task_id=$1
agent=$2
model=$3
phase=$4
workdir=$5

case "$task_id" in
  ''|*[!A-Za-z0-9._-]*|.*) echo "Invalid TASK_ID: $task_id" >&2; exit 64 ;;
esac
case "$phase" in
  plan|execute) ;;
  *) usage; exit 64 ;;
esac
if [ ! -d "$workdir" ]; then
  echo "Work directory does not exist: $workdir" >&2
  exit 66
fi
workdir=$(CDPATH= cd -- "$workdir" && pwd)

relay_home=${AGENT_RELAY_HOME:-"$HOME/.agent-relay"}
tasks_dir="$relay_home/tasks"
outbox_dir="$relay_home/outbox"
mkdir -p "$tasks_dir" "$outbox_dir"

task_file="$tasks_dir/$task_id.md"
result_file="$outbox_dir/$task_id.result.md"
log_file="$outbox_dir/$task_id.log"
exit_file="$outbox_dir/$task_id.EXIT"
done_file="$outbox_dir/$task_id.DONE"
failed_file="$outbox_dir/$task_id.FAILED"
diff_file="$outbox_dir/$task_id.diff"
rm -f "$result_file" "$log_file" "$exit_file" "$done_file" "$failed_file" "$diff_file"
: >"$log_file"

started_at=$(date +%s)

finish() {
  finish_rc=$1
  ended_at=$(date +%s)
  elapsed=$((ended_at - started_at))

  if [ ! -s "$result_file" ]; then
    cp "$log_file" "$result_file"
  fi
  if [ ! -e "$result_file" ]; then
    : >"$result_file"
  fi

  exit_tmp="$exit_file.tmp.$$"
  {
    echo "rc=$finish_rc"
    echo "elapsed_seconds=$elapsed"
    echo "agent=$agent"
    echo "model=$model"
    echo "phase=$phase"
  } >"$exit_tmp"
  mv "$exit_tmp" "$exit_file"

  if [ "$finish_rc" -eq 0 ]; then
    : >"$done_file"
    rm -f "$failed_file"
  else
    : >"$failed_file"
    rm -f "$done_file"
  fi
}

fail() {
  fail_message=$1
  fail_rc=${2:-1}
  echo "$fail_message" | tee -a "$log_file" >&2
  finish "$fail_rc"
  exit "$fail_rc"
}

if [ ! -f "$task_file" ]; then
  fail "Task brief not found: $task_file" 66
fi

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repo_dir=$(CDPATH= cd -- "$script_dir/.." && pwd)
config_file="$repo_dir/config/agents.json"
if [ ! -f "$config_file" ]; then
  config_file="$repo_dir/config/agents.example.json"
fi
if [ ! -f "$config_file" ]; then
  fail "Agent configuration not found." 78
fi

python_cmd=${AGENT_RELAY_PYTHON:-}
if [ -z "$python_cmd" ]; then
  if command -v python3 >/dev/null 2>&1; then
    python_cmd=python3
  elif command -v python >/dev/null 2>&1; then
    python_cmd=python
  else
    fail "Python 3 is required to read agent configuration." 69
  fi
fi
if ! "$python_cmd" -c 'import sys; raise SystemExit(0 if sys.version_info[0] == 3 else 1)' >/dev/null 2>&1; then
  fail "A working Python 3 interpreter is required." 69
fi

if [ "$phase" = plan ]; then
  stage_instruction="【本次 = PLAN 阶段】只读分析产方案，不要修改任何文件。"
  sandbox=read-only
else
  stage_instruction="【本次 = EXECUTE 阶段】现在直接修改文件落地，并真实运行验收命令，把输出作为证据附在结尾。"
  sandbox=workspace-write
fi
prompt=$(printf '%s\n\n%s' "$stage_instruction" "$(cat "$task_file")")
effort=${AGENT_RELAY_EFFORT:-medium}

command_file=$(mktemp "${TMPDIR:-/tmp}/agent-relay-command.XXXXXX") || fail "Could not create temporary file." 73
cleanup() {
  rm -f "$command_file"
}
trap cleanup EXIT HUP INT TERM

export AGENT_RELAY_CONFIG_FILE="$config_file"
export AGENT_RELAY_AGENT="$agent"
export AGENT_RELAY_PROMPT="$prompt"
export AGENT_RELAY_WORKDIR="$workdir"
export AGENT_RELAY_MODEL="$model"
export AGENT_RELAY_EFFORT_VALUE="$effort"
export AGENT_RELAY_RESULT_FILE="$result_file"
export AGENT_RELAY_SANDBOX_VALUE="$sandbox"

if ! "$python_cmd" - "$command_file" <<'PY'
import json
import os
import sys

config_path = os.environ["AGENT_RELAY_CONFIG_FILE"]
agent_name = os.environ["AGENT_RELAY_AGENT"]
with open(config_path, encoding="utf-8") as handle:
    data = json.load(handle)
entry = data.get("agents", {}).get(agent_name)
if not isinstance(entry, dict):
    raise SystemExit("Unknown agent: " + agent_name)
command = entry.get("command")
mode = entry.get("mode")
if mode not in {"native-output", "stdout"} or not isinstance(command, list) or not command:
    raise SystemExit("Invalid configuration for agent: " + agent_name)
values = {
    "{prompt}": os.environ["AGENT_RELAY_PROMPT"],
    "{workdir}": os.environ["AGENT_RELAY_WORKDIR"],
    "{model}": os.environ["AGENT_RELAY_MODEL"],
    "{effort}": os.environ["AGENT_RELAY_EFFORT_VALUE"],
    "{result}": os.environ["AGENT_RELAY_RESULT_FILE"],
    "{sandbox}": os.environ["AGENT_RELAY_SANDBOX_VALUE"],
}
expanded = []
for item in command:
    if not isinstance(item, str):
        raise SystemExit("Command arguments must be strings: " + agent_name)
    for placeholder, value in values.items():
        item = item.replace(placeholder, value)
    expanded.append(item)
with open(sys.argv[1], "wb") as handle:
    handle.write(mode.encode("utf-8") + b"\0")
    for item in expanded:
        handle.write(item.encode("utf-8") + b"\0")
PY
then
  fail "Could not load command template for agent: $agent" 78
fi

command=()
IFS= read -r -d '' output_mode <"$command_file"
while IFS= read -r -d '' argument; do
  command+=("$argument")
done < <(tail -c "+$(( ${#output_mode} + 2 ))" "$command_file")

if [ "${#command[@]}" -eq 0 ]; then
  fail "Agent command is empty: $agent" 78
fi
if ! command -v "${command[0]}" >/dev/null 2>&1; then
  fail "Agent CLI is not available in PATH: ${command[0]}" 127
fi

set +e
(
  cd "$workdir" || exit 66
  "${command[@]}"
) 2>&1 | tee "$log_file"
rc=${PIPESTATUS[0]}
set -e

if [ "$output_mode" = stdout ]; then
  cp "$log_file" "$result_file"
elif [ ! -s "$result_file" ]; then
  cp "$log_file" "$result_file"
fi

if [ "$phase" = execute ] && git -C "$workdir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git -C "$workdir" diff --no-ext-diff >"$diff_file" 2>>"$log_file" || true
fi

infra_pattern='ProviderModelNotFoundError|Model not found|AuthenticationError|Unauthorized|invalid api key'
if ! grep -q '[^[:space:]]' "$log_file" "$result_file" || grep -Eiq "$infra_pattern" "$log_file" "$result_file"; then
  if [ "$rc" -eq 0 ]; then
    rc=1
  fi
fi

finish "$rc"
exit "$rc"
