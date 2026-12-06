import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
models = runpy.run_path(str(ROOT / "bin/models"))


class GeneratorTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / "bin").mkdir()
        shutil.copy(ROOT / "bin/models", self.root / "bin")
        schemas = self.root / "database/schema"
        schemas.mkdir(parents=True)
        self.snapshot = schemas / "notes.sql"
        self.snapshot.write_text("""
            CREATE TABLE `notes` (
              `owner_id` bigint unsigned NOT NULL,
              `id` int AUTO_INCREMENT,
              `body` varchar(100) NOT NULL DEFAULT 'it''s a (note), ok',
              `flags` enum('a', 'b') DEFAULT NULL,
              `ratio` double,
              `price` decimal(10, 2),
              PRIMARY KEY (`id`, `owner_id`),
              KEY `owner` (`owner_id`)
            ) ENGINE=InnoDB;
        """)

    def run_models(self, *args):
        return subprocess.run(
            [self.root / "bin/models", *args], cwd=ROOT, capture_output=True, text=True,
            env=dict(os.environ, HAKANA_BIN=str(models["HAKANA_BIN"])),
        )

    def test_types_defaults_and_compound_key_order(self):
        name, fields, pk = models["schema"](self.snapshot)
        self.assertEqual(name, "notes")
        self.assertEqual(pk, ["id", "owner_id"])
        self.assertEqual(fields, [
            ("owner_id", "int", False, False), ("id", "int", False, True),
            ("body", "string", False, True), ("flags", "string", True, True),
            ("ratio", "float", True, False), ("price", "string", True, False),
        ])
        code = models["render"](self.snapshot)
        self.assertEqual(set(code), {"Notes.hack", "NotesFields.hack", "NotesQuery.hack", "types.hack"})
        self.assertIn("?'id' => int", code["types.hack"])
        self.assertIn("->eq(#id, $id)->eq(#owner_id, $owner_id)", code["Notes.hack"])
        self.assertNotIn("function pageAfter", code["NotesQuery.hack"])

    def test_read_only_and_projection(self):
        self.snapshot.with_suffix(".json").write_text(json.dumps({
            "class_name": "NotesView", "skip_insert": True, "skip_update": True,
            "column_sets": {"Preview": ["body", "id"]},
        }))
        code = models["render"](self.snapshot)
        self.assertNotIn("function update(", code["NotesViewQuery.hack"])
        self.assertNotIn("function insert(", code["NotesView.hack"])
        self.assertIn("type NotesViewPreview = shape(\n  'id' => int,\n  'body' => string", code["types.hack"])

    def test_drift_check_and_regenerate(self):
        self.assertNotEqual(self.run_models("--check").returncode, 0)
        self.assertEqual(self.run_models("--table", "notes").returncode, 0)
        self.assertEqual(self.run_models("--check").returncode, 0)
        path = self.root / "generated/notes/Notes.hack"
        expected = path.read_bytes()
        path.write_text("drift")
        self.assertNotEqual(self.run_models("--check").returncode, 0)
        self.assertEqual(path.read_text(), "drift")
        self.assertEqual(self.run_models().returncode, 0)
        self.assertEqual(path.read_bytes(), expected)

    def test_table_regeneration_removes_obsolete_classes(self):
        self.assertEqual(self.run_models().returncode, 0)
        directory = self.root / "generated/notes"
        custom = directory / "Custom.hack"
        custom.write_text("namespace Custom;\n")
        self.snapshot.with_suffix(".json").write_text('{"class_name": "Types"}')
        self.assertNotEqual(self.run_models("--table", "notes", "--check").returncode, 0)
        self.assertTrue((directory / "NotesQuery.hack").exists())
        self.assertEqual(self.run_models("--table", "notes").returncode, 0)
        self.assertEqual({p.name for p in directory.iterdir()}, {
            "Types.hack", "TypesFields.hack", "TypesQuery.hack", "model_types.hack", custom.name,
        })
        self.assertEqual(self.run_models("--check").returncode, 0)

    def test_unsupported_type_is_an_error(self):
        self.snapshot.write_text("CREATE TABLE notes (position POINT);")
        with self.assertRaisesRegex(ValueError, "unsupported SQL type"):
            models["render"](self.snapshot)


if __name__ == "__main__":
    unittest.main()
