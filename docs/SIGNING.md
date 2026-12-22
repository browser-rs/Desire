# 稳定代码签名（Keychain 零反复授权）

## 为什么

Release 最初是 **adhoc/linker-signed**：macOS 的 Keychain ACL 把条目绑定到
designated requirement，而 adhoc 的 requirement 是 **cdhash**——每次发新构建
cdhash 都变，用户升级后第一次读 `app-secrets-v1` 会被要求授权一次。

2026-12-18 **实测更正**：固定自签证书（`Desire Local Signing`）只能稳定
**ACL designated requirement**，不能消除每次更新后的钥匙串授权。macOS 26 的
`securityd` 还会校验 **ACL partition list**：对没有 Apple Team ID 的自签应用，
partition ID 是本次二进制的 **cdhash**；每次更新 cdhash 变化，日志出现
`ACL partition mismatch: client cdhash:… ACL ("cdhash:…", "teamid:F8JZTX6J52")`
并弹登录密码框。用户点“始终允许”只会把当次 cdhash 加入分区表，下一次更新仍会弹。
新创建的自签条目也一样：测试中同一路径、同一自签证书的两次不同构建在 login
keychain 上仍触发 partition mismatch（临时 keychain 不强制此校验，不能用它代替
login keychain 复测）。

**结论**：只有 Apple 签发、带 Team ID（当前 `F8JZTX6J52`）的签名证书才能让
partition ID 跨版本稳定为 `teamid:F8JZTX6J52`；自签只能作为过渡。它不改变
Gatekeeper 现状（非 notarized 仍需手动放行安装）。

## 迁移到 Apple 签名（2026-12-18 起）

1. **证书**：用 Xcode 账户（Team `F8JZTX6J52`，Personal Team）生成新的
   Apple Development 证书，输出/导出为 `~/.config/desire-signing/apple-env.sh`
   （与旧自签 `env.sh` 分开保存，0600、不进仓库；私钥/口令只在本地）。
   本机 2026-12-18 已由 Xcode 自动签名生成新证书（CN `Apple Development:
   WenQiang Zhao (FXD98A98Q5)`，有效期至 2027-12-05），首次 `codesign` 访问
   其私钥需要在钥匙串弹窗点一次“始终允许”或导出 p12 时输入登录密码。
2. **桥梁版本**：v0.9.37 已于 2026-12-18 用旧 `Desire Local Signing` 自签发布
   （tag `v0.9.37` → `bf2ce175` / 构建 678，保证已安装的 v0.9.36 可以应用内升级）；
   它包含 `UpdateSigningPolicyCore`，允许旧自签叶子升级到绑定 Team `F8JZTX6J52`
   的 Apple 签名新包（也允许同 Team 的 Apple 证书续期与回滚到旧自签备份）。
3. **切换发布**：v0.9.38 及以后用 Apple Development 证书签名
   （`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh scripts/release.sh …`
   或届时把 `env.sh` 换成 Apple 身份）。v0.9.37 已发布、不再重签；已装 v0.9.37 的应用内更新会接受；
   之后 Keychain partition 命中 `teamid:F8JZTX6J52`（既有条目已含该分区），
   不再每次更新弹登录密码；证书续期由同 Team 规则接受（首次 ACL 变更仍可能
   需授权一次）。未装 v0.9.37 的旧版仍需先经过自签过渡版或手动重装一次。
   2026-12-18 已按此完成 **v0.9.38**（构建 679，tag `v0.9.38` → `ef6a0519`）：双架构包由
   `Apple Development: WenQiang Zhao (FXD98A98Q5)` / Team `F8JZTX6J52` 签名；发布前用真实
   v0.9.37 自签资产 + 临时 Apple-signed v0.9.38 副本做封闭实例假 feed 回放，15/15 通过并
   命中 `apple-team-transition`。

## 一次性生成 + 上传 secrets

```bash
# 在仓库根（或任意目录）生成：证书/私钥/p12/随机口令
bash scripts/setup-signing.sh

# 按输出提示把 4 个 secrets 写入 GitHub（私钥只进 secrets，不进仓库）
gh secret set MACOS_SIGNING_P12 --body "$(base64 < DesireLocalSigning/DesireLocalSigning.p12 | tr -d '\n')" --repo browser-rs/Desire
gh secret set MACOS_SIGNING_PASSWORD --body "$(cat DesireLocalSigning/p12-password.txt)" --repo browser-rs/Desire
gh secret set MACOS_SIGNING_KEYCHAIN_PASSWORD --body "$(cat DesireLocalSigning/keychain-password.txt)" --repo browser-rs/Desire
gh secret set MACOS_SIGNING_IDENTITY --body "Desire Local Signing" --repo browser-rs/Desire
```

上传后删除/移出 `DesireLocalSigning/`（脚本默认输出目录已被 `.gitignore` 忽略）。
**不要**把 p12、key.pem 或口令提交到仓库。

## CI 行为

`release.yml` 的两个架构构建在版本校验后执行 `scripts/sign-app.sh "$APP"`：

- `MACOS_SIGNING_P12` 存在 → 建临时 keychain、导入 p12、`codesign --force --deep
  --options runtime --timestamp=none`，随后 `codesign --verify`；
- secrets 缺失 → 打印 "leaving app unsigned (adhoc)"，保持旧行为，不阻塞发版。

**本地发版（`scripts/release-local.sh`，2026-12-16 起默认）**：本机签名身份保存在
`~/.config/desire-signing/env.sh`（0600；目录 `~/.config/desire-signing/`，**不提交
仓库**），脚本启动时自动加载并调用同一个 `scripts/sign-app.sh`。没有身份时脚本默认拒绝
发布，只有显式 `--allow-adhoc` 才允许 ad-hoc——**ad-hoc 包会被旧版应用内更新拒绝**
（`UpdateChecker` 要求新包与运行中的 app 叶子证书 DER 完全一致；v0.9.27 首轮本地构建曾因
此报 “updated app is not signed with a certificate”，已用原证书重签重发恢复）。
2026-12-16 经批准用一次性加密 workflow 从 GitHub secrets 取回旧 `DesireLocalSigning`
后保存到本机，后续本地构建继续用同一证书；不要把 p12/口令/密码写进仓库或日志。

CI（push 触发的构建）不签名，仍用 `CODE_SIGNING_ALLOWED=NO`。

## 本地验证过的事实

- `openssl pkcs12 -export -legacy` 生成的 p12 才能被 macOS `security import` 接受
  （OpenSSL 3 默认的强加密会报 MAC verification failed）；脚本已带 `-legacy`。
- 同一证书对两份 app 副本分别签名，designated requirement 完全一致：
  `identifier "me.siwi.Desire" and certificate root = H"cf7d…"`；`codesign --verify
  --deep --strict` 通过。
- 测试证书只放在 `/tmp`，没有进入登录 keychain 或仓库。

## 回退

删掉 GitHub secrets 后，release.yml 自动回到 unsigned/adhoc 行为；已安装的旧签名
证书不影响现有条目（新构建只是重新走一次 ACL 授权）。

2026-12-18 已按此完成 **v0.9.39**（构建 680，tag `v0.9.39` → `8313cfb7`）：双架构包由
`Apple Development: WenQiang Zhao (FXD98A98Q5)` / Team `F8JZTX6J52` 签名，两架构 Release
构建零警告，远端资产 digest 与本地校验三方一致。

2026-12-19 已按此完成 **v0.9.40**（构建 681，tag `v0.9.40` → `310bcc46`）：双架构包由
`Apple Development: WenQiang Zhao (FXD98A98Q5)` / Team `F8JZTX6J52` 签名，两架构 Release
构建零警告，远端资产 digest 与本地校验三方一致。

2026-12-21 **v0.9.46 签名事件（回退旧自签）**：本机 Apple Development 证书
（`5080CCBB…`，Team `F8JZTX6J52`）在当日 17:54（UTC+8）被 Apple 吊销（OCSP
`revoked`；疑似同账号在 MacBook 上 Xcode 自动签名新建/替换证书触发）。Apple Development
签名后的 arm64 包被 Gatekeeper 判定信任失败并移入废纸篓，释放流程未建 tag。按
`UpdateSigningPolicyCore` 的 `legacy-rollback` 兼容规则（运行中 Team `F8JZTX6J52` →
旧自签叶子 `7dee3410…`），改用 `~/.config/desire-signing/env.sh` 的 `Desire Local Signing`
重跑 `release-local.sh 0.9.46 --from build --reuse-build` 完成双架构签名/上传/回验；
tag `v0.9.46` → `e9e97137` / 构建 687。v0.9.45 升级会被策略接受，首次读钥匙串可能多授权
一次；请尽快只在一台 Mac 的 Xcode → Settings → Accounts → Team `F8JZTX6J52` →
Manage Certificates 生成/导出新的 Apple Development 证书（含私钥 `.p12`）更新
`apple-env.sh`，下一版按 `apple-team-transition` 切回 Apple 签名。不要把同一 Personal
Team 在多台 Mac 上同时开自动签名任其各自续期，否则会互相吊销旧证书。

2026-12-21 晚 **本机已换发新 Apple Development 证书**：用 Xcode 自动签名（`xcodebuild ... -allowProvisioningUpdates`）在本机生成
`Apple Development: WenQiang Zhao (FXD98A98Q5)` 新证书，SHA-1
`9243E9F928CEC9363DB7224355A66A0BC1E542BA`（Team `F8JZTX6J52`，serial
`55C0DAB6F3AB1F63E3DD2D6649C8D38F`，有效期至 2027-12-21 12:27 UTC），并从 login keychain
导出 p12 更新 `~/.config/desire-signing/apple-env.sh`（旧文件备份
`apple-env.sh.revoked-5080.bak`，0600；`MACOS_SIGNING_IDENTITY` 用新 SHA-1 避开同名旧证书）。
已验证：Debug app 副本用新证书重签 `codesign --verify` 通过、Gatekeeper/`desire-tools info`
侧车握手通过、`security find-identity` 显示有效（旧 `2EF3A0E7…`/`5080CCBB…` 保持 revoked，不经新
配置使用）。随后用户确认，已用 `release-local.sh 0.9.46 --from package` 重签并覆盖上传 v0.9.46 双架构资产（tag
`e9e97137` / 回执不变；新包均由新 Apple 证书签名，资产大小/SHA-256 见发版记录；v0.9.46 旧重签前为
`legacy-rollback` 包，v0.9.45 → 新 Apple 包按 same-team 规则兼容，v0.9.46 legacy 旧副本按
apple-team-transition 兼容）。后续发版继续用新 Apple 证书。不要在两台 Mac 上同时让 Xcode 自动续期同
一 Personal Team，只在一台生成后导出 p12 共用。

2026-12-22 **Apple Development 证书再次被吊销 — 固定回稳定自签**：发 v0.9.48 时新证书
`9243E9F9…`（Team `F8JZTX6J52`，2026-12-21 晚生成）再次被 Apple 吊销
（`SecStaticCode`/`spctl` 报 `CSSMERR_TP_CERT_REVOKED`），Gatekeeper 把签名后的
app 移入废纸篓并使 arm64 sidecar 握手失败。根因确认：同一个 Apple ID 可以登录
多台 Mac，但不能让多台 Mac 的 Xcode 自动签名各自管理同一 Personal Team 的开发
证书——另一台 Mac 的自动签名会新建/替换并吊销旧证书。**从此固定使用
`~/.config/desire-signing/env.sh` 的 `Desire Local Signing` 自签发版**（默认，
不需要设置 `DESIRE_SIGNING_ENV`）；`apple-env.sh` 已改名为
`apple-env.sh.revoked-9243.bak`（0600）封存，不再用于发版。`UpdateSigningPolicyCore`
的 `legacy-rollback` 允许 v0.9.47（Apple Team）→ v0.9.48（旧自签）升级；代价是
macOS 26 上每次更新后首次读取 `app-secrets-v1` 可能再要求一次登录密码
（无 Team ID 的 partition=cdhash 限制）。如未来要恢复 Apple 证书免弹窗：必须只用
一台 Mac 生成并导出 p12 **手动签名**（其他 Mac 退出该 Apple ID 的 Xcode 自动签名
或关闭自动管理），或改用付费 Apple Developer Program 的 Developer ID Application
证书并 notarize；不要再启用多机 Xcode 自动签名。
