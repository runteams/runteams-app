"""Disposable desktop for the simulator connection integration test."""

import argparse
import base64
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import signal
from pathlib import Path
import tempfile
import threading
from unittest.mock import patch
from zipfile import ZipFile



def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--relay-url", default="http://127.0.0.1:18792",
                        help="Relay used by the disposable desktop and simulator.")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="runteams-local-qa-") as directory:
        os.environ["RUNTEAMS_DATA"] = directory
        os.environ["RUNTEAMS_AUTOMATION_DISPATCH"] = "0"
        os.environ["RUNTEAMS_RELAY_URL"] = args.relay_url
        run(Path(directory))


def run(root):
    from runteams_core.application.local_application import LocalApplication
    from runteams_core.employees.employee_references import source_reference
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
                value = app.dispatch("POST", "/api/settings/mobile/connect", {"can_control": True})
                app.mobile_device.sync()
                value = {"code": value["code"], "file_digest": file_digest}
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
            directory = app.runtime.work_core().root / "artifacts"
            reference = pipeline_references.reference("a" * 64, "pipelines/qa.json")
            employee_reference = source_reference("a" * 64, "employees/qa.json")
            avatar = b'<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256"><rect width="256" height="256" rx="56" fill="#407f72"/><circle cx="128" cy="128" r="55" fill="#e5f4e8"/></svg>'
            frozen = {
                "employee_reference": employee_reference,
                "employee": {"name": "验收员工", "avatar": "preset:colleague:colleague-001"},
                "pipeline_work": {"reference": reference, "position_key": "confirm", "asset": {
                    "pipeline": graph, "avatar": "assets/team.svg", "avatar_file": {
                        "sha256": hashlib.sha256(avatar).hexdigest(), "content_base64": base64.b64encode(avatar).decode("ascii"),
                    },
                }},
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
                    " VALUES(?,'局域网直连验收','{}','blocked',?,?)", (json.dumps(employee_reference), now, now),
                ).lastrowid
                workflow = db.execute(
                    "INSERT INTO workflow_runs(task_id,state,cursor_key,snapshot_json,created_at,updated_at)"
                    " VALUES(?,'blocked','confirm',?,?,?)", (task, json.dumps(frozen), now, now),
                ).lastrowid
                employee_run = db.execute(
                    "INSERT INTO employee_runs(workflow_run_id,position_key,attempt,state,input_json,output_json,created_at,updated_at)"
                    " VALUES(?,'confirm',1,'completed',?,'{}',?,?)",
                    (workflow, json.dumps({"employee_reference": employee_reference}), now, now),
                ).lastrowid
                directory.mkdir(parents=True, exist_ok=True)
                file = directory / "review.zip"
                with ZipFile(file, "w") as archive:
                    archive.writestr("results.dat", b"review-result\n" * 512_000)
                with file.open("rb") as stream:
                    file_digest = hashlib.file_digest(stream, "sha256").hexdigest()
                db.execute("INSERT INTO artifacts(employee_run_id,name,ref,meta_json,created_at) VALUES(?,?,?,?,?)",
                           (employee_run, "验收附件", str(file),
                            json.dumps({"purpose": "attachment", "path": "review.zip", "size": file.stat().st_size,
                                        "employee_reference": employee_reference}), now))
        with (
            patch.object(source_pipeline_flow.control, "read", return_value={"status": "running"}),
            patch.object(source_pipeline_flow.work, "work", return_value={}),
            ThreadingHTTPServer(("127.0.0.1", 18793), Handler) as server,
        ):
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
