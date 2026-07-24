已修改 [examples/hello.sh](<workdir>/examples/hello.sh)：

- 新增 `--help` 和 `-h`，输出 `Usage: hello.sh [--help|-h]`
- 默认行为仍输出 `Hello, world!`
- 可执行权限保持为 `755`
- 未修改其他文件，未执行 commit/push

## ACCEPTANCE 自检

- [x] `bash -n examples/hello.sh` → exit `0`
- [x] `examples/hello.sh --help | grep -q '^Usage:'` → exit `0`
- [x] `examples/hello.sh -h | grep -q '^Usage:'` → exit `0`
- [x] `test "$(examples/hello.sh)" = 'Hello, world!'` → exit `0`

附加核验：

```text
help_output=Usage: hello.sh [--help|-h]
default_output=Hello, world!
permission=755 (-rwxr-xr-x)
```