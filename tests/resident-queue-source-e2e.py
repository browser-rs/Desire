#!/usr/bin/env python3
"""待跑队列来源级暂停与按来源取消 E2E（v0.9.42 W-14）。

封闭实例：来源暂停拒绝新入队 source-paused、不影响其它来源、恢复后入队、
按来源取消遵守 confirm/running/active claim 规则、暂停集合 64 上限、
持久化重启后仍生效、快照 residentqueuesource。
"""
import json
import pathlib
import subprocess
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from e2e_guard import dev_bundle, wait_bridge
from v0942_e2e_helpers import call, ok, require_hermetic, finish, snapshot_ok

ROOT = pathlib.Path(__file__).resolve().parent.parent


def queue():
    return call("GET", "/resident/queue")


def clear():
    call("POST", "/resident/queue/debug", {"action": "clear"})


def simulate(entries):
    return call("POST", "/resident/queue/simulate", {"entries": entries})


def main():
    data_dir = require_hermetic()
    if not data_dir:
        return 3
    tag = str(int(time.time()))
    src_a = f"scheduled:weekly-{tag}"
    src_b = f"background:other-{tag}"
    secret = f"PROMPT-SECRET-W14-{tag}"
    try:
        clear()
        # Pause A: new A rejected, B allowed; response/list metadata.
        paused = call("POST", "/resident/queue/source/pause", {
            "sourceKey": src_a, "paused": True})
        ok("W-14 pause: response ok/pausedSources",
           paused.get("ok") is True and paused.get("sourceKey") == src_a
           and paused.get("paused") is True and src_a in paused.get("pausedSources", []),
           paused)
        blocked = simulate([{"title": "Blocked weekly", "prompt": secret,
                             "sourceKey": src_a, "dedupeKey": f"rq-a-{tag}"}])
        ok("W-14 pause: new enqueue from paused source rejected source-paused",
           blocked.get("ok") is False and blocked.get("code") == "source-paused"
           and queue().get("count") == 0
           and secret not in json.dumps(blocked), blocked)
        other = simulate([{"title": "Other allowed", "prompt": secret,
                           "sourceKey": src_b, "dedupeKey": f"rq-b-{tag}"}])
        q_after = queue()
        ok("W-14 pause: other source enqueue still allowed",
           other.get("ok") is True and q_after.get("count") == 1
           and src_a in q_after.get("pausedSources", [])
           and (q_after.get("sourceCounts") or {}).get(src_b) == 1, (other, q_after))
        ok("W-14 queue payload: pausedSources/sourcePaused metadata",
           q_after.get("pausedSources") == sorted(q_after.get("pausedSources") or [])
           and any(item.get("sourceKey") == src_b for item in q_after.get("items") or []),
           q_after)
        # Freeze dequeue globally so background runner does not consume queued rows
        # during the source-control assertions.
        call("POST", "/resident/queue/pause", {"paused": True})
        # Resume and fill A with pending + one running entry.
        resumed = call("POST", "/resident/queue/source/pause", {
            "sourceKey": src_a, "paused": False})
        added_a = simulate([
            {"title": "Weekly pending 1", "prompt": secret, "sourceKey": src_a,
             "dedupeKey": f"rq-a1-{tag}"},
            {"title": "Weekly pending 2", "prompt": secret, "sourceKey": src_a,
             "dedupeKey": f"rq-a2-{tag}"},
            {"title": "Weekly pending 3", "prompt": secret, "sourceKey": src_a,
             "dedupeKey": f"rq-a3-{tag}"},
        ])
        ids_a = added_a.get("ids") or []
        ok("W-14 resume: source can enqueue again",
           resumed.get("ok") is True and added_a.get("ok") is True
           and len(ids_a) == 3 and src_a not in resumed.get("pausedSources", []),
           (resumed, added_a))
        if len(ids_a) >= 2:
            call("POST", "/resident/queue/debug", {"action": "claim", "id": ids_a[1]})
            marked = call("POST", "/resident/queue/debug", {
                "action": "markrunning", "id": ids_a[1]})
            ok("W-14 setup: one weekly entry marked running", marked.get("ok") is True, marked)
        # Cancel missing confirm.
        noc = call("POST", "/resident/queue/source/cancel", {"sourceKey": src_a})
        ok("W-14 cancel: confirm required",
           noc.get("ok") is False and noc.get("code") == "confirm-required", noc)
        before_count = queue().get("count")
        cancelled = call("POST", "/resident/queue/source/cancel", {
            "sourceKey": src_a, "confirm": True})
        remaining = queue()
        rows = remaining.get("items") or []
        running_row = next((x for x in rows if x.get("id") == (ids_a[1] if len(ids_a) > 1 else "")), {})
        ok("W-14 cancel: removes pending, skips running, keeps other source",
           cancelled.get("ok") is True and cancelled.get("removed") == 2
           and cancelled.get("skippedRunning") == 1
           and cancelled.get("skippedActive") == 0
           and cancelled.get("remainingForSource") == 1
           and remaining.get("count") == before_count - 2
           and any(x.get("sourceKey") == src_b for x in rows)
           and running_row.get("state") in ("running", "claimed"),
           (cancelled, rows))
        # Pause with no matching entries is ok with removed 0.
        empty = call("POST", "/resident/queue/source/cancel", {
            "sourceKey": f"source:empty-{tag}", "confirm": True})
        ok("W-14 cancel: no matching source returns removed 0",
           empty.get("ok") is True and empty.get("removed") == 0, empty)

        # Stale claim entry can be cancelled; active foreign claim skipped.
        queue_boot = call("POST", "/resident/queue/debug", {
            "action": "status"}).get("bootID") or "current-boot"
        stale_entries = simulate([
            {"title": "Weekly stale", "prompt": secret, "sourceKey": src_a,
             "dedupeKey": f"rq-stale-{tag}"},
            {"title": "Weekly foreign", "prompt": secret, "sourceKey": src_a,
             "dedupeKey": f"rq-foreign-{tag}"},
        ])
        stale_ids = stale_entries.get("ids") or []
        if len(stale_ids) == 2:
            call("POST", "/resident/queue/debug", {
                "action": "writeclaim", "id": stale_ids[0], "state": "claimed",
                "bootID": "stale-old-boot", "ageSeconds": 3600})
            call("POST", "/resident/queue/debug", {
                "action": "writeclaim", "id": stale_ids[1], "state": "claimed",
                "bootID": queue_boot, "ageSeconds": 1})
            again = call("POST", "/resident/queue/source/cancel", {
                "sourceKey": src_a, "confirm": True})
            ok("W-14 cancel: stale claim removed, active foreign claim skipped",
               again.get("ok") is True and again.get("removed") == 1
               and again.get("skippedActive") == 1
               and again.get("skippedRunning") == 1, again)
        call("POST", "/resident/queue/pause", {"paused": False})
        # Pause set cap 64.
        caps = []
        for i in range(64):
            caps.append(call("POST", "/resident/queue/source/pause", {
                "sourceKey": f"cap:{tag}:{i}", "paused": True}))
        over = call("POST", "/resident/queue/source/pause", {
            "sourceKey": f"cap:{tag}:over", "paused": True})
        ok("W-14 cap: 64 paused sources allowed, 65th rejected",
           all(r.get("ok") is True for r in caps)
           and over.get("ok") is False and over.get("code") == "too-many-paused-sources",
           over)
        # Unpause all cap sources, keep A paused for restart persistence check.
        for i in range(64):
            call("POST", "/resident/queue/source/pause", {
                "sourceKey": f"cap:{tag}:{i}", "paused": False})
        call("POST", "/resident/queue/source/pause", {"sourceKey": src_a, "paused": True})
        call("POST", "/resident/queue/source/pause", {"sourceKey": src_b, "paused": True})
        before_restart = queue()
        ok("W-14 prefs: paused sources persisted in bridge state",
           src_a in before_restart.get("pausedSources", [])
           and src_b in before_restart.get("pausedSources", []), before_restart)

        restart = subprocess.run(
            ["bash", str(ROOT / "tools/launch-hermetic.sh"), data_dir,
             "--app", dev_bundle()], cwd=ROOT, capture_output=True, text=True, timeout=60)
        ok("W-14 restart: hermetic relaunch succeeds",
           restart.returncode == 0 and wait_bridge(15) is not None, restart.stderr[-300:])
        after_restart = queue()
        ok("W-14 restart: paused sources persist",
           src_a in after_restart.get("pausedSources", [])
           and src_b in after_restart.get("pausedSources", []), after_restart)
        still_blocked = simulate([{"title": "After restart", "prompt": secret,
                                   "sourceKey": src_a, "dedupeKey": f"rq-restart-{tag}"}])
        ok("W-14 restart: paused source still rejects new enqueue",
           still_blocked.get("ok") is False and still_blocked.get("code") == "source-paused",
           still_blocked)
        snap, png = snapshot_ok("residentqueuesource")
        ok("W-14 snapshot residentqueuesource PNG", png, snap)
        return finish()
    finally:
        try:
            for src in [src_a, src_b]:
                call("POST", "/resident/queue/source/pause", {"sourceKey": src, "paused": False})
            # Best-effort clean cap sources left from interrupts.
            for i in range(64):
                call("POST", "/resident/queue/source/pause", {
                    "sourceKey": f"cap:{tag}:{i}", "paused": False})
            call("POST", "/resident/queue/pause", {"paused": False})
            clear()
        except Exception:
            pass


if __name__ == "__main__":
    sys.exit(main())
