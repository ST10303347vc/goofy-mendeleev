import importlib.util
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


@unittest.skipUnless(sys.platform == "win32", "Windows Hello runs on Windows")
class WindowsHelloGateTests(unittest.TestCase):
    origin = "http://localhost:8000"

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        db_path = Path(directory.name) / "tracker.db"
        main_path = Path(__file__).resolve().parents[1] / "backend" / "main.py"
        spec = importlib.util.spec_from_file_location("backend.hello_test_main", main_path)
        main = importlib.util.module_from_spec(spec)
        with patch.dict(os.environ, {"GOOFY_DB_PATH": str(db_path)}):
            spec.loader.exec_module(main)
        with main.database(write=True) as conn:
            conn.execute("INSERT INTO windows_hello VALUES (1, ?, ?, 0, 1)", (b"test-id", b"test-key"))
        self.app = main.app
        self.client = self.app.test_client()

    def get(self, client, path):
        return client.get(path, base_url=self.origin)

    def post(self, client, path, origin=None):
        return client.post(path, json={}, base_url=self.origin, headers={"Origin": origin or self.origin})

    def unlocked_client(self):
        client = self.app.test_client()
        with client.session_transaction(base_url=self.origin) as session:
            session["hello_generation"] = 1
        return client

    def test_locked_session_can_only_read_public_data(self):
        self.assertEqual(self.get(self.client, "/api/dashboard").status_code, 423)
        response = self.client.put(
            "/api/reflection", json={"note": "private"}, base_url=self.origin, headers={"Origin": self.origin},
        )
        self.assertEqual(response.status_code, 423)
        status = self.get(self.client, "/api/hello/status")
        self.assertTrue(status.json["enabled"])
        self.assertFalse(status.json["unlocked"])
        progress = self.get(self.client, "/api/public-progress")
        self.assertEqual(progress.json, {"task_points": 0, "yearly_workouts": 0})
        health = self.get(self.client, "/api/windows-health")
        self.assertEqual(health.status_code, 200)
        self.assertEqual(set(health.json), {"available", "cpu", "disk", "memory"})

    def test_lock_revokes_other_unlocked_browser_sessions(self):
        first, second = self.unlocked_client(), self.unlocked_client()
        self.assertEqual(self.get(second, "/api/dashboard").status_code, 200)
        response = self.post(first, "/api/hello/lock")
        self.assertEqual(response.status_code, 200)
        self.assertFalse(response.json["unlocked"])
        self.assertEqual(self.get(second, "/api/dashboard").status_code, 423)

    def test_disable_requires_an_unlocked_same_origin_session(self):
        self.assertEqual(self.post(self.client, "/api/hello/disable").status_code, 423)
        unlocked = self.unlocked_client()
        self.assertEqual(self.post(unlocked, "/api/hello/disable", "http://localhost:8001").status_code, 403)
        self.assertEqual(self.get(self.client, "/api/dashboard").status_code, 423)
        response = self.post(unlocked, "/api/hello/disable")
        self.assertEqual(response.status_code, 200)
        self.assertFalse(response.json["enabled"])
        self.assertEqual(self.get(self.client, "/api/dashboard").status_code, 200)
