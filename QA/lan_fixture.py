"""Disposable desktop for the simulator LAN integration test."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import tempfile
from unittest.mock import patch



def main():
    with tempfile.TemporaryDirectory(prefix="runteams-local-qa-") as directory:
        os.environ["RUNTEAMS_DATA"] = directory
        os.environ["RUNTEAMS_AUTOMATION_DISPATCH"] = "0"
        run(Path(directory))


def run(root):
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
                value = app.mobile_device.configure("connect", {"can_control": True, "mode": "lan"})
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
            print("RunTeams local test fixture is ready on port 18793", flush=True)
            server.serve_forever()
    finally:
        app.close()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
