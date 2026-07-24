---
name: orchestrate
description: Coordinate local CLI agents through plan, review, execute, and machine-verifiable acceptance stages.
---

# Agent Relay Orchestration

Use this skill when a primary agent should select and supervise another local CLI agent while retaining responsibility for review and acceptance.

## Storage and configuration

Set the relay root when needed:

```bash
export AGENT_RELAY_HOME="${AGENT_RELAY_HOME:-$HOME/.agent-relay}"
```

The wrapper creates `$AGENT_RELAY_HOME/tasks` and `$AGENT_RELAY_HOME/outbox`. Copy `config/agents.example.json` to `config/agents.json` to customize commands. Credentials must be read from environment variables; never write them into configuration files.

## Keep tasks small

Do not hand a delegated agent one large, multi-deliverable request. A single dispatch should touch at most a handful of files and produce one coherent, independently reviewable outcome. If a request spans several unrelated files or concerns, split it into several `TASK-<id>-partN` briefs and dispatch them one at a time — plan, review, execute, accept — rather than batching everything into one giant execute.

This is not a style preference. A task that is too large is hard to review (the diff becomes noise), hard to roll back cleanly, and hands the delegated agent more one-shot authority than any single review pass can meaningfully check. It also tends to hide failures: an agent asked to do five things at once may report five checkmarks while one of them silently failed.

A related trap: never ask a delegated agent to, as one step inside its own task, invoke *another* CLI agent on your behalf. That inner call is a dispatch in its own right and belongs at the orchestration layer — as its own task, with its own review — not nested inside another agent's execution, where a failure there is much harder to attribute.

## Workflow

1. Run `bin/status.sh` to see configured agents, CLI availability, and local totals. Use `bin/status.sh --deep` only when live health probes are appropriate.
2. Select an agent and model based on the task, available CLI, and desired review independence. Do not infer exact remaining quota: most subscription-based CLIs cannot expose it.
3. Break the request into small, independently verifiable tasks (see "Keep tasks small" above) before writing any brief.
4. Write a task brief at `$AGENT_RELAY_HOME/tasks/<TASK_ID>.md` using the template below. Make every acceptance command deterministic and machine-verifiable.
5. Dispatch a read-only plan:

   ```bash
   bin/dispatch.sh <TASK_ID> <agent> <model> plan <workdir>
   ```

6. Review `$AGENT_RELAY_HOME/outbox/<TASK_ID>.result.md`. Tighten the task brief if scope, risks, files, or acceptance evidence are incomplete.
7. Dispatch execution:

   ```bash
   bin/dispatch.sh <TASK_ID> <agent> <model> execute <workdir>
   ```

8. Inspect the result, log, EXIT record, and execute-phase diff. Independently run every acceptance command before accepting the work.
9. If there are more subtasks in the breakdown from step 3, move to the next one only after this one is accepted.

The wrapper, not the delegated agent, writes `<TASK_ID>.result.md`, `.log`, `.EXIT`, `.DONE` or `.FAILED`, and an execute-phase `.diff` for Git worktrees. The agent must not create marker files. `.EXIT` is the authoritative process-finished signal; `.DONE` means the wrapper classified the run as successful.

## Task brief template

```markdown
# TASK-<short-id>

## 背景
Explain the goal and current behavior.

## 阶段
Set by the dispatch argument: `plan` or `execute`.

## 范围
List allowed changes and explicit non-goals.

## 交付物
List exact files and observable outcomes.

## 约束
State the work root, forbidden files, compatibility, safety, and privacy rules.

## 验收标准
Provide deterministic commands with expected exit codes or exact output.

## 输出契约
The final response summarizes changes and includes acceptance evidence. The wrapper writes result, log, EXIT, DONE/FAILED, and diff artifacts; the agent does not write marker files.
```

## Review rules

- Reject a plan that proposes changes outside the brief.
- Treat all delegated output as untrusted until the diff and commands are checked.
- A zero CLI exit code is insufficient without the requested acceptance evidence.
- Infrastructure errors, empty output, or a `.FAILED` marker require investigation or another agent/model selection.
