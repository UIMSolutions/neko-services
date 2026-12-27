from pathlib import Path
import tempfile
import unittest
from check_service_package_paths import check


class PathsTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.manifests = [Path("dub.sdl"), Path("service/dub.sdl"), Path("portal/dub.sdl"), Path("portal/backend/dub.sdl")]
        for p in self.manifests:
            (self.root / p).parent.mkdir(parents=True, exist_ok=True)
        self.write("dub.sdl", 'name "neko-services"\nsubPackage "./service/"\ndependency ":service" path="."')
        self.write("service/dub.sdl", 'name "service"')
        self.write("portal/dub.sdl", 'dependency "neko-services:service" path=".."')
        self.write("portal/backend/dub.sdl", 'dependency "neko-services:service" path="../.."')

    def write(self, name, content):
        (self.root / name).write_text(content, encoding="utf-8")

    def test_correct_paths(self):
        self.assertEqual(check(self.root, self.manifests), [])

    def test_registry_lookup_rejected(self):
        self.write("portal/dub.sdl", 'dependency "neko-services:service" version="*"')
        self.assertTrue(check(self.root, self.manifests))

    def test_wrong_base_rejected(self):
        self.write("portal/dub.sdl", 'dependency "neko-services:service" path="../.."')
        self.assertTrue(check(self.root, self.manifests))

    def test_obsolete_package_rejected(self):
        self.write("portal/dub.sdl", 'dependency "neko-platform:service" path=".."')
        self.assertTrue(check(self.root, self.manifests))

    def test_comment_ignored(self):
        self.write("portal/dub.sdl", '// dependency "neko-services:service" version="*"')
        self.assertEqual(check(self.root, self.manifests), [])

    def test_registration_required(self):
        self.write("dub.sdl", 'name "neko-services"')
        self.assertTrue(check(self.root, self.manifests))
