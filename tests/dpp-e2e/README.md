# DPP 真机 E2E（审批闸门 + 事件驱动回合）

⚠️ **启动与收尾一律走现行规矩，别按老办法来**（2026-12-05 订正）：不要
`pkill -x Desire`（按进程名会连安装版一起杀），也不要裸 `open --args --automation`
（会从用户真实存储恢复会话）。用 `tools/launch-hermetic.sh --fresh`（后台启动、
必带 `--data-dir`、偏好隔离），收尾经桥 `POST /app/quit` 或 `tests/e2e_guard.py`
的 `quit_dev_instance()`。安装版开着不影响这套（寻址只认开发实例）。

前置手工步骤（顺序敏感）：

1. 构建并以封闭实例启动：
   `xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire -configuration Debug build`
   `bash tools/launch-hermetic.sh --fresh`
2. **快照并改写访问等级**（闸门 E2E 需要 autoEdit；app 退出时 didSet 会用当前值
   覆盖 aiFullAccess，两个键都要还原）：
   `defaults read me.siwi.Desire aiAccessLevel` / `aiFullAccess` 记录原值 →
   `defaults write me.siwi.Desire aiAccessLevel -int 1` + `aiFullAccess -bool false`
3. 起常驻 fixture/假 LLM：`nohup python3 tests/dpp-e2e/serve_daemon.py &`
   （8877 = DPP fixture，8880 = 假 OpenAI SSE；**必须独立进程**——脚本内线程
   会随脚本退出死掉，制造"网络错误"假象）
4. `python3 tests/dpp-e2e/gate_e2e.py --use-daemon`（审批闸门 27 项：A local
   免审 / B deny / C allow_once / **D 逐动作放行——alwaysAllow 落成 站点×动作
   规则，二次执行全程无审批卡**）
   `python3 tests/dpp-e2e/event_e2e.py`（事件驱动回合 8 项）
   `python3 tests/dpp-e2e/upload_wellknown_e2e.py`（站点级 + upload，7 项）
   `python3 tests/dpp-e2e/sdk_live_e2e.py`（线上 SDK——**外部依赖**
   desire.mankong.icu/desire-sdk.js 已部署，5 项）
   `python3 tests/dpp-e2e/snap_e2e.py`（Agent 工具隔离世界迁移回归：快照/点击，4 项）
   `python3 tests/dpp-e2e/upload_wellknown_e2e.py` 需 daemon 以
   `DPP_UPLOAD_FILE=<工作区内文件>` 启动（upload 步骤的存在性校验）。

   **跑任何闸门/事件 E2E 前必须把访问等级设为 autoEdit**（fullAccess 下
   闸门第一分支全静默放行，B/C 轮会假绿为"无审批直接执行"——同一错误踩过
   两次）：`defaults write me.siwi.Desire aiAccessLevel -int 1` +
   `aiFullAccess -bool false`，测完恢复原值（app 退出时 didSet 会用当前值
   覆盖 aiFullAccess，两个键都要还原）。
5. 收尾：经桥退出实例（`curl -s -X POST http://127.0.0.1:8799/app/quit`）→ 还原两个 defaults 键 →
   `pkill -f serve_daemon` → `lsof -nP -iTCP:8877 -iTCP:8880` 确认端口释放。

脚本自身负责：模型档案重定向与还原（并核对）、事件模式复位、测试会话按 id
删除。 gate_e2e.py 断言细节见文件头注释。
