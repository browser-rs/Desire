# bsdiff / bspatch 4.3（第三方，仅开发与发布流水线用）

上游：Colin Percival，<https://www.daemonology.net/bsdiff/>（BSD 2-clause，许可文本在
两个 `.c` 文件的头部）。取的是 Debian 的原始码包 `bsdiff_4.3.orig.tar.gz`
（sha256 `18821588b2dc5bf159aa37d3bcb7b885d85ffd1e19f23a0c57a58723fea85f48`），
与本机 `/usr/bin/bspatch` 同一份算法/格式（BSDIFF40，bzip2 分块）。

**为什么放进来**：应用内差量更新需要一个**产补丁**的工具（`bsdiff`），
macOS 只自带 `bspatch`；为了不往用户机器上装软件、也让 CI 可复现，这里编译一份。

**不进应用包**：只有 `tests/update-e2e.py` 与 `.github/workflows/release.yml` 会编译它；
客户端应用拿到的差量包由 `/usr/bin/bspatch` 回放（系统自带）。

## 编译

```bash
# bspatch.c 没包含 <sys/types.h>（上游依赖 FreeBSD 的 stdio.h 带出来），
# 用 -include 补上，不改上游源码。
cc -O2 -include sys/types.h tools/third_party/bsdiff/bsdiff.c  -o /tmp/bsdiff  -lbz2
# 回放校验（CI 自检用；macOS 客户端用系统 /usr/bin/bspatch）
cc -O2 -include sys/types.h tools/third_party/bsdiff/bspatch.c -o /tmp/bspatch -lbz2
```
