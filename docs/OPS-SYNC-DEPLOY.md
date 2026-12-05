# 同步服务端部署清单（2026-10-29，v0.8.17/0.8.18 服务端增量）

> 本机无 docker daemon，镜像构建在部署机做。铁律照旧（scripts/README）：
> **build-migrate → migrate → build-api → run.sh** 四步不许跳。

## 待部署的服务端增量（都在仓库 main）

| 增量 | 迁移 | 说明 |
|---|---|---|
| 0017 growth_events（v0.8.3 归因，**当时欠账**） | 0017 | 归因 v1 事件表 |
| excerpts 第十三同步域（v0.8.17） | 无迁移 | 纯 DOMAINS 白名单加行 |
| 多档案域键 `bookmarks@<profileUUID>`（v0.8.18 方案 A） | **0018** sync_domain_widen | `sync_items`/`sync_pull_cursors` 的 domain varchar(32)→(64)；应用层 is_valid_domain 校验 base 域 + 后缀 charset |
| ebooks 第十五同步域（v0.8.37） | 无迁移 | `DOMAINS` 白名单加行；未部署时客户端只有 ebooks 域失败，其他域照常 |
| 同步日配额 + API 2.0（v0.8.38） | **0019** sync_usage | 按用户/日/域记账；`/sync/usage`、`/meta/capabilities`、`/health` 细分、`/metrics`、`x-request-id`、remote ack/stats/cleanup |
| 查询索引审计（v0.8.38） | **0020** query_indexes | 同步拉取复合游标索引、remote inbox device/id 与 created_at 索引 |
| API 账号安全与运营面（v0.8.80） | **0021** session_versions_audit_quota | users/devices token_version、恢复码列、audit_events、sync_quota_daily；`sync_history_items.domain` 加宽到 64 并把误落 `sync_items` 的 `history@<uuid>` 搬进历史表 |
| API 存储上限与可信来源（v0.8.81 批 1） | **0022** sync_user_storage | 按用户同步存储字节计数（含历史表回填），push 事务内锁行/超限拒绝；配合 `DESIRE_API_TRUST_PROXY` / `DESIRE_API_USER_STORAGE_BYTES` |
| 远程大文件中转（v0.8.92 件 3） | **0023** remote_blobs | 手机 ↔ Mac 的 blob 中转表：只有 id / 账号 / 桌面设备 / 收件方 / 元信息密文 / 大小 / 过期时间，**没有内容列也没有文件名**；文件落 `DESIRE_REMOTE_BLOB_DIR`（**新增一块服务器存储面：磁盘、备份、清理都要跟上**，多实例必须共享卷）。配合 `DESIRE_REMOTE_BLOB_*` |

## 部署机步骤

```bash
cd <repo> && git pull
./scripts/build-migrate.sh          # 迁移执行器镜像
./scripts/migrate.sh                # 跑迁移（0019→0023，幂等可重放）
./scripts/build-api.sh              # API 镜像（双架构；内含 /app/desire-admin）
./scripts/run.sh api                # 滚动重启 API
```

## 新增环境变量（v0.8.81 批 1）

| 变量 | 默认 | 说明 |
|---|---|---|
| `DESIRE_API_TRUST_PROXY` | `false` | 前面是自己可信反代时才设 `true`，才读 `x-forwarded-for`；否则只用 TCP 对端（防伪造/限流共享）。 |
| `DESIRE_API_USER_STORAGE_BYTES` | `268435456` | 每用户同步 payload 总字节上限；`0` = 不限。超限 push 返回 413，提示清理旧数据。 |

## 远程大文件中转的环境变量（v0.8.92 件 3，迁移 0023）

| 变量 | 默认 | 说明 |
|---|---|---|
| `DESIRE_REMOTE_BLOB_DIR` | `data/remote-blobs` | blob 落盘根目录（`<user_id>/<id 前两位>/<id>`）。**多实例部署必须指向共享卷**；目录要纳入磁盘告警。 |
| `DESIRE_REMOTE_BLOB_MAX_BYTES` | `104857600` | 单个 blob 上限（密文字节），超出 413。 |
| `DESIRE_REMOTE_BLOB_QUOTA_BYTES` | `1073741824` | 每账号 blob 存量上限；`0` = 不限。 |
| `DESIRE_REMOTE_BLOB_TTL_HOURS` | `168` | 保留小时数。过期回收是惰性的（每次上传前清本账号的），没有常驻任务；需要手工清就调 `POST /remote/blobs/cleanup`。 |

验证：`python3 tools/api-remote-blob-smoke.py`（30 步；磁盘与查库断言需要 `DESIRE_REMOTE_BLOB_DIR` / `DATABASE_URL`）。

## 部署后验证（真端点）

```bash
python3 tools/api-remote-smoke.py        # 既有人点对账 10 步
# 摘录域（应 200，不再是 404）：
curl -s https://api.mankong.icu/v9/sync/excerpts -H "Authorization: Bearer <token>"
# 多档案域（应 200）：
curl -s "https://api.mankong.icu/v9/sync/bookmarks@00000000-0000-0000-0000-000000000000" -H "Authorization: Bearer <token>"
# ebooks 域（应 200，不再是 404）：
curl -s https://api.mankong.icu/v9/sync/ebooks -H "Authorization: Bearer <token>"
# v0.8.38：能力声明 / 配额 / 可观测（健康应 200 且 db=true；metrics 需 token）：
curl -s https://api.mankong.icu/v9/meta/capabilities
# v0.8.80 运维 CLI 已在 API 镜像里：
docker exec desire-api /app/desire-admin user list
# v0.8.81：DB 级账号安全 E2E（需要 dev 环境明文验证码 + 已跑 0022）
python3 tests/api-db-e2e.py --base http://127.0.0.1:18090
curl -s https://api.mankong.icu/v9/health
curl -s https://api.mankong.icu/v9/sync/usage -H "Authorization: Bearer <token>"
# v0.8.80：能力声明应含 tokenVersioning/accountRecovery/auditLog/atomicSyncQuota；
# 登出后旧 access token 立即 401（不再等 2h），恢复码/审计流程见 docs/ROADMAP-0.8.80-PLAN.md
curl -s https://api.mankong.icu/v9/meta/capabilities
curl -s https://api.mankong.icu/v9/metrics -H "Authorization: Bearer $DESIRE_API_METRICS_TOKEN"
# 任一响应头应带 x-request-id
```

## 客户端依赖

- excerpts 域：0.8.17+ 客户端（旧客户端不发该域，部署先后无影响）。
- 多档案：0.8.18+ 客户端在**非默认档案**下才发 `@` 后缀域——默认档案用户
  完全不受部署影响（域键与存量一致）。

## 本机容器验证记录（2026-11-28）

前提：Apple `container` 的 `container-mysql`（127.0.0.1:3306）与 `container-redis`
（127.0.0.1:6379）已运行；`desire` 库迁移前备份到
`/tmp/desire-db-backup/desire-before-0021.sql`。

1. **迁移 0019–0022**：`DATABASE_URL=… MIGRATIONS_DIR=crates/common/migrations ./scripts/migrate.sh`
   → `migrations ok: db schema is up to date`；`_sqlx_migrations` 最高版本 22，
   `audit_events`/`sync_user_storage`/`users.token_version`/`devices.token_version` 均存在。
2. **API 镜像**：`./scripts/build-api.sh v0.8.82-verify arm64` 构建成功；
   以容器内网地址（MySQL 192.168.64.4 / Redis 192.168.64.3）启动后
   `/health` 返回 `db=true, redis=true`。
3. **DB 级账号安全 E2E**：`python3 tests/api-db-e2e.py` → **15/15**（logout 吊销、
   改密旧 access 401、当前设备 refresh 可续、恢复码一次性、全端吊销）。
4. **镜像内 admin**：`container exec <api> /app/desire-admin user list` 正常输出。
5. **migrate 镜像**：`./scripts/build-migrate.sh v0.8.82-verify arm64` 构建成功，
   以同一 env 运行 → `migrations ok: db schema is up to date`。

注意：本机验证使用 dev 库与 Apple container 网络；生产迁移仍需按本文顶部
`desire-migrate` 单点执行，不能把本机结果当作生产部署已完成。
