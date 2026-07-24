# TASK-hello-world-task

## 背景

`examples/hello.sh` 当前无参数运行时输出一行问候。需要为它增加一个可发现的帮助入口，同时保持默认行为不变。

## 阶段

本样例用于 `execute` 阶段；阶段指令由 `dispatch.sh` 自动添加。

## 范围

- 只修改 `examples/hello.sh`。
- 增加 `--help` 和 `-h` 参数处理。
- 不增加依赖，不修改其他文件。

## 交付物

- `examples/hello.sh` 在收到 `--help` 或 `-h` 时，打印以 `Usage:` 开头的一行并退出 0。
- 不传参数时仍输出原来的 `Hello, world!` 并退出 0。

## 约束

- 保持脚本为可移植 Bash，并保留可执行权限。
- 不执行 Git commit 或 push。
- 不创建 wrapper 的结果或标记文件。

## 验收标准（要求可机器核验）

1. `bash -n examples/hello.sh` 退出 0。
2. `examples/hello.sh --help | grep -q '^Usage:'` 退出 0。
3. `examples/hello.sh -h | grep -q '^Usage:'` 退出 0。
4. `test "$(examples/hello.sh)" = 'Hello, world!'` 退出 0。

## 输出契约

- 最终回复说明改动，并逐条附上验收命令的真实结果。
- `result.md`、`.log`、`.EXIT`、`.DONE`/`.FAILED` 和 `.diff` 由 wrapper 自动写；agent 不处理这些文件。
