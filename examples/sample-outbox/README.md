# Sample outbox

This is a real (redacted) output produced by `bin/dispatch.sh` for
`examples/hello-world-task.md`, run against the `codex` CLI. It shows what a
successful `execute` run leaves behind:

- `TASK-hello-world-task.EXIT` — the authoritative completion marker (rc, timing, agent, model, phase)
- `TASK-hello-world-task.DONE` — present because rc was 0
- `TASK-hello-world-task.diff` — the actual code change
- `TASK-hello-world-task.result.md` — the agent's final message, including its acceptance self-check

The raw `.log` file is intentionally omitted here: it's a full transcript of
the underlying CLI's internal tool calls, which tends to include local
machine details that aren't meaningful outside the machine that produced it.
Your own runs will still get a `.log` in your outbox for debugging.
