"""Disposable desktop for the simulator connection integration test."""

import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import signal
from pathlib import Path
import tempfile
import threading
from unittest.mock import patch



def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--relay-url", help="Use a reachable HTTPS relay for the test.")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="runteams-local-qa-") as directory:
        os.environ["RUNTEAMS_DATA"] = directory
        os.environ["RUNTEAMS_AUTOMATION_DISPATCH"] = "0"
        run(Path(directory), relay_url=args.relay_url)


def run(root, *, relay_url=None):
    from runteams_core.application.local_application import LocalApplication
    from runteams_core.pipelines import pipeline_references, source_pipeline_flow
    from runteams_core.storage.repository import utc_now
    from runteams_core.work.device_work import DeviceWorkStorage

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path == "/fixture":
                with app.runtime.scope(), DeviceWorkStorage().connect() as db:
                    db.execute("UPDATE tasks SET state='blocked' WHERE id=?", (task,))
                    db.execute("UPDATE workflow_runs SET state='blocked',snapshot_json=? WHERE id=?",
                               (json.dumps(frozen), workflow))
                settings = {"can_control": True, "mode": "relay" if relay_url else "lan"}
                if relay_url:
                    settings["relay_url"] = relay_url
                value = app.dispatch("POST", "/api/settings/mobile/connect", settings)
                if relay_url:
                    saved = app.dispatch("GET", "/api/settings/mobile", {})
                    if saved["relay_url"] != relay_url.rstrip("/"):
                        raise RuntimeError("Relay address was not saved")
                    app.mobile_device.sync()
                value = {"code": value["code"]}
            elif self.path == "/state":
                with app.runtime.scope(), DeviceWorkStorage().connect(readonly=True) as db:
                    row = db.execute("SELECT state,snapshot_json FROM workflow_runs WHERE id=?", (workflow,)).fetchone()
                    value = {"state": row["state"], "answer": json.loads(row["snapshot_json"]).get("pipeline_response")}
            else:
                self.send_error(404)
                return
            content = json.dumps(value).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(content)))
            self.end_headers()
            self.wfile.write(content)

    app = LocalApplication(root)
    stopping = threading.Event()
    worker = None
    graph = {
        "name": "直连验收",
        "positions": [{"key": "confirm", "kind": "approval", "name": "审批", "prompt": "签发这份报告？"}],
        "states": [{"key": "done", "kind": "done", "name": "完成"}],
        "edges": [
            {"from": "confirm", "to": "done", "when": "approved"},
            {"from": "confirm", "to": "done", "when": "rejected"},
        ],
    }
    try:
        with app.runtime.scope():
            storage = DeviceWorkStorage()
            storage.initialize()
            reference = pipeline_references.reference("a" * 64, "pipelines/qa.json")
            frozen = {
                "employee_reference": {},
                "pipeline_work": {"reference": reference, "position_key": "confirm", "asset": {"pipeline": graph}},
                "pipeline_visit": 1,
                "pipeline_waiting": {
                    "kind": "result", "position_key": "confirm", "source_run_id": None,
                    "result": {"status": "blocked", "output": {}},
                    "human_request": {
                        "question": "报告使用哪个范围？",
                        "options": [{"label": "本周数据", "description": "仅使用本周", "input_mode": "none"}],
                    },
                },
            }
            with storage.connect() as db:
                now = utc_now()
                task = db.execute(
                    "INSERT INTO tasks(employee_reference,title,payload_json,state,created_at,updated_at)"
                    " VALUES('{}','局域网直连验收','{}','blocked',?,?)", (now, now),
                ).lastrowid
                workflow = db.execute(
                    "INSERT INTO workflow_runs(task_id,state,cursor_key,snapshot_json,created_at,updated_at)"
                    " VALUES(?,'blocked','confirm',?,?,?)", (task, json.dumps(frozen), now, now),
                ).lastrowid
        with (
            patch.object(source_pipeline_flow.control, "read", return_value={"status": "running"}),
            patch.object(source_pipeline_flow.work, "work", return_value={}),
            ThreadingHTTPServer(("127.0.0.1", 18793), Handler) as server,
        ):
            if relay_url:
                worker = threading.Thread(target=app.mobile_device.run, args=(stopping,), daemon=True)
                worker.start()
            print("RunTeams connection fixture is ready on port 18793", flush=True)
            server.serve_forever()
    finally:
        stopping.set()
        if worker is not None:
            worker.join()
            app.mobile_device.configure("disconnect", {})
        app.close()


if __name__ == "__main__":
    def stop(_signal, _frame):
        raise KeyboardInterrupt

    signal.signal(signal.SIGTERM, stop)
    try:
        main()
    except KeyboardInterrupt:
        pass
