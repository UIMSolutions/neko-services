import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from folders import snapshot


class MaildirTest(unittest.TestCase):
    def test_counts_only(self):
        with TemporaryDirectory() as work:
            root = Path(work)
            for box in (root, root / ".Sent"):
                for part in ("cur", "new"):
                    (box / part).mkdir(parents=True)
            (root / "cur/private").write_text("secret")
            (root / "new/link").symlink_to(root / "cur/private")
            (root / "new/.ignored").touch()
            (root / "new/message").touch()
            data = snapshot(root, "lab", "alice")
            self.assertEqual((data["inbox"], data["sent"]), (2, 0))
            self.assertEqual(set(data), {"version", "instance", "owner", "captured", "inbox", "sent"})
            self.assertNotIn("private", json.dumps(data))
            self.assertEqual((root / "cur/private").read_text(), "secret")
            (root / ".Trash").symlink_to(root)
            with self.assertRaises(ValueError):
                snapshot(root, "lab", "alice")
            with self.assertRaises(ValueError):
                snapshot(root, "../", "alice")
