#!/usr/bin/env bash
# 后端本地开发栈（v0.8.92 件 10）：MySQL 8 + Redis 跑容器（docker/compose.yml），
# 迁移与 API 跑宿主机（cargo run——增量构建快，能直接调试）。
#
# 用法：scripts/dev-stack.sh up|down|reset|status|logs
#   up     拉起 MySQL/Redis 并等就绪 → 仓库根没有 .env 就按 .env.api.example 生成 →
#          跑全部迁移 → 后台起 API（日志 /tmp/desire-api.log）→ 等 /health 200
#   down   停 API 与容器（MySQL 数据保留在卷 desire_mysql-data 里）
#   reset  down + 删卷 + up（空库从 0001 跑到最新迁移：改迁移后的干净复验）
#   status 容器 / API 进程 / /health
#   logs   跟 API 日志
#
# 环境规则：API 与 desire-migrate 启动时读**仓库根的 `.env`**（dotenvy），
# `.env.api.example` 是它的样例；本脚本不往进程里注入别的变量。
# 只停自己起的 API（按 /tmp/desire-api.pid），不按进程名找。
set -euo pipefail

cd "$(dirname "$0")/.."

COMPOSE=(docker compose -f docker/compose.yml)
ENV_FILE=".env"
API_LOG=/tmp/desire-api.log
API_PID_FILE=/tmp/desire-api.pid
API_URL=http://127.0.0.1:18090

need_compose() {
  docker compose version >/dev/null 2>&1 || {
    echo "需要 docker compose，本机没有——见 docker/compose.yml 头注释" >&2
    exit 2
  }
}

api_pid() { [ -f "$API_PID_FILE" ] && cat "$API_PID_FILE" || true; }

api_alive() {
  local pid
  pid="$(api_pid)"
  [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null
}

stop_api() {
  if api_alive; then
    kill -TERM "$(api_pid)" 2>/dev/null || true
    for _ in $(seq 1 40); do api_alive || break; sleep 0.25; done
  fi
  rm -f "$API_PID_FILE"
}

wait_health() {
  for _ in $(seq 1 120); do
    if curl -sf --max-time 2 "$API_URL/health" >/dev/null 2>&1; then return 0; fi
    if ! api_alive; then
      echo "API 进程已退出，日志尾部：" >&2
      tail -20 "$API_LOG" >&2 || true
      return 1
    fi
    sleep 0.5
  done
  echo "等 /health 超时，日志尾部：" >&2
  tail -20 "$API_LOG" >&2 || true
  return 1
}

case "${1:-}" in
  up)
    need_compose
    stop_api
    "${COMPOSE[@]}" up -d --wait mysql redis
    if [ ! -f "$ENV_FILE" ]; then
      cp .env.api.example "$ENV_FILE"
      echo "已按 .env.api.example 生成 $ENV_FILE"
    fi
    set -a
    # shellcheck disable=SC1090
    . "./$ENV_FILE"
    set +a
    cargo run -q -p desire-common --bin desire-migrate
    APPLIED="$("${COMPOSE[@]}" exec -T mysql mysql -uroot -proot desire -Nse \
      "SELECT COUNT(*) FROM _sqlx_migrations" 2>/dev/null | tr -d '[:space:]')"
    echo "迁移已应用：${APPLIED:-?} / $(ls crates/common/migrations/*.sql | wc -l | tr -d ' ')"
    # cargo run 在 Unix 上 exec 成目标进程，$! 就是 API 自己的 pid。
    nohup cargo run -q -p desire-api --bin desire-api > "$API_LOG" 2>&1 &
    echo $! > "$API_PID_FILE"
    wait_health
    echo "API 就绪：$API_URL（日志 $API_LOG）"
    ;;
  down)
    stop_api
    need_compose
    "${COMPOSE[@]}" down
    ;;
  reset)
    stop_api
    need_compose
    "${COMPOSE[@]}" down -v
    "$0" up
    ;;
  status)
    need_compose
    "${COMPOSE[@]}" ps
    if api_alive; then
      echo "API 进程 $(api_pid) 在跑"
      curl -s --max-time 2 "$API_URL/health" || true
      echo
    else
      echo "API 未运行"
    fi
    ;;
  logs)
    exec tail -n 40 -f "$API_LOG"
    ;;
  *)
    sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac
