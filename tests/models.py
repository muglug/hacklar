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
        self.assertEqual(set(code), {"Notes.hack", "NotesFields.hack", "NotesQuery.hack", "NotesRelations.hack", "types.hack"})
        self.assertIn("?'id' => int", code["types.hack"])
        self.assertIn("->where(#id, $id)->where(#owner_id, $owner_id)", code["Notes.hack"])
        self.assertIn("Hacklar\\JobModel<Notes, (int, int)>", code["Notes.hack"])
        self.assertIn("tuple($model->getAttribute(#id), $model->getAttribute(#owner_id))", code["Notes.hack"])
        self.assertIn("C\\count($value) === 2", code["Notes.hack"])
        self.assertIn("tuple($value[0] as int, $value[1] as int)", code["Notes.hack"])
        self.assertIn("->newQueryForRestoration($key[0], $key[1])->useWritePdo()->first()", code["Notes.hack"])
        self.assertNotIn("function pageAfter", code["NotesQuery.hack"])
        self.snapshot.write_text("""
            CREATE TABLE notes (
              id INT NOT NULL, label VARCHAR(20) NOT NULL, point DOUBLE NOT NULL,
              preferences JSON, enabled BOOLEAN, price DECIMAL(24, 3),
              birthday DATE, last_seen TIMESTAMP,
              PRIMARY KEY (label, point, id)
            );
        """)
        model = models["render"](self.snapshot)["Notes.hack"]
        self.assertIn("Hacklar\\JobModel<Notes, (string, float, int)>", model)
        self.assertIn("tuple($value[0] as string, $value[1] as float, $value[2] as int)", model)
        self.assertIn("protected function schemaCasts()", model)
        for field, cast, storage in [
            ("preferences", "array", "string"), ("enabled", "boolean", "int"),
            ("price", "decimal:3", "string"), ("birthday", "date", "string"),
            ("last_seen", "datetime", "string"),
        ]:
            self.assertIn(f"'{field}' => '{cast}'", model)
            self.assertIn(f"public ?{storage} ${field}", model)

    def test_find_or_fail_uses_exact_primary_key_types(self):
        self.snapshot.write_text("""
            CREATE TABLE notes (
              id INT NOT NULL, label VARCHAR(20) NOT NULL, point DOUBLE NOT NULL,
              PRIMARY KEY (label, point, id)
            );
        """)
        files = models["render"](self.snapshot)
        signature = "string $label, float $point, int $id): Awaitable<Notes>"
        self.assertIn("findOrFail(string $label, float $point, int $id, ?Hacklar\\Executor $db = null): Awaitable<Notes>", files["Notes.hack"])
        self.assertIn("static::query($db)->findOrFail($label, $point, $id)", files["Notes.hack"])
        self.assertIn("findOrFail(" + signature, files["NotesQuery.hack"])
        self.assertIn("->where(#label, $label)->where(#point, $point)->where(#id, $id)", files["NotesQuery.hack"])
        self.assertIn(
            "requireModel(await $this->find($label, $point, $id), vec[$label, $point, $id])",
            files["NotesQuery.hack"],
        )

        self.snapshot.write_text("CREATE TABLE notes (label TEXT NOT NULL);")
        files = models["render"](self.snapshot)
        self.assertNotIn("function findOrFail", files["Notes.hack"])
        self.assertNotIn("function findOrFail", files["NotesQuery.hack"])

    def test_reserved_attribute_columns_keep_typed_labels(self):
        reserved = ("snakeAttributes", "attributeCastCache", "attributeCastSnapshot", "classCastCache")
        self.snapshot.write_text(
            "CREATE TABLE notes (id INT NOT NULL PRIMARY KEY, " +
            ", ".join(f"{column} TEXT NOT NULL" for column in reserved) + ");"
        )
        code = models["render"](self.snapshot)
        for name in reserved:
            self.assertNotIn(f"public string ${name}", code["Notes.hack"])
            self.assertIn(f"Hacklar\\Column<string> {name}", code["NotesFields.hack"])
            self.assertIn(f"'{name}' => $this->getAttribute(#{name})", code["Notes.hack"])

    def test_compound_record_keys_and_search(self):
        config = self.snapshot.with_suffix(".json")
        config.write_text(json.dumps({"record_events": True, "searchable": ["body"]}))
        code = models["render"](self.snapshot)
        self.assertIn("LAST_INSERT_ID()", code["NotesRecords.hack"])
        self.assertIn("last_insert_rowid()", code["NotesRecords.hack"])
        self.assertIn("->where(#id, $key['id'])->where(#owner_id, $key['owner_id'])", code["NotesRecords.hack"])
        self.assertIn("searchColumns(vec['body']", code["NotesQuery.hack"])
        for invalid in ["id", "missing", {}]:
            config.write_text(json.dumps({"searchable": [invalid]}))
            with self.assertRaisesRegex(ValueError, "string columns"):
                models["render"](self.snapshot)

    def test_generated_keys(self):
        config = self.snapshot.with_suffix(".json")
        config.write_text(json.dumps({"generated_key": "uuid7"}))
        with self.assertRaisesRegex(ValueError, "single string primary key"):
            models["render"](self.snapshot)
        self.snapshot.write_text("CREATE TABLE notes (id VARCHAR(40) NOT NULL PRIMARY KEY, body TEXT NOT NULL);")
        for kind, method in [("uuid4", "orderedUuid"), ("uuid7", "uuid7"), ("ulid", "ulid")]:
            config.write_text(json.dumps({"generated_key": kind, "record_events": True}))
            files = models["render"](self.snapshot)
            self.assertIn(f"Str::{method}()", files["Notes.hack"])
            self.assertIn(f"Str::{method}()", files["NotesRecords.hack"])
            self.assertIn("Hacklar\\JobModel<Notes, string>", files["Notes.hack"])
            self.assertIn("$value ==> $value as string", files["Notes.hack"])
        config.write_text(json.dumps({"generated_key": "unknown"}))
        with self.assertRaisesRegex(ValueError, "generated_key"):
            models["render"](self.snapshot)

    def test_encrypted_columns(self):
        config = self.snapshot.with_suffix(".json")
        for invalid in [{"id": "string"}, {"body": "bytes"}, {"missing": "object"}]:
            config.write_text(json.dumps({"encrypted": invalid}))
            with self.assertRaisesRegex(ValueError, "encrypted"):
                models["render"](self.snapshot)
        config.write_text(json.dumps({"encrypted": {"body": "string"}, "searchable": ["body"]}))
        with self.assertRaisesRegex(ValueError, "non-searchable"):
            models["render"](self.snapshot)

    def test_soft_deletes_configuration(self):
        fixture = ROOT / "tests/fixtures/soft_deletes"
        source = models["render"](fixture / "soft_delete_records.sql")
        indent = models["indentation"]()
        self.assertIn(f"\n{indent * 3}/* HAKANA_IGNORE[StrictObjectEquality]",
                      source["SoftDeleteRecordQuery.hack"])
        for name, contents in source.items():
            self.assertNotIn("HAKANA_IGNORE[Unused", contents, name)
            formatted = subprocess.run(
                [models["HAKANA_BIN"], "format", "--root", ROOT],
                input=contents, text=True, capture_output=True, check=True,
            ).stdout
            self.assertEqual(formatted, (fixture / "generated" / "soft_delete_records" / name).read_text(), name)

        config = self.snapshot.with_suffix(".json")
        self.snapshot.write_text("""
            CREATE TABLE notes (
              id INTEGER PRIMARY KEY, deleted_at TIMESTAMP NULL
            );
        """)
        config.write_text(json.dumps({"soft_deletes": True}))
        generated = models["render"](self.snapshot)
        self.assertIn("const string DELETED_AT = 'deleted_at';", generated["Notes.hack"])
        self.assertIn("function onlyTrashed()", generated["NotesQuery.hack"])
        for invalid in ["missing", {}, 1, "id"]:
            config.write_text(json.dumps({"soft_deletes": invalid}))
            with self.assertRaisesRegex(ValueError, "soft_deletes requires"):
                models["render"](self.snapshot)

    def test_soft_delete_creation_uses_typed_keys_and_factory_defaults(self):
        config = self.snapshot.with_suffix(".json")
        config.write_text(json.dumps({"soft_deletes": True}))
        self.snapshot.write_text("""
            CREATE TABLE notes (
              team TEXT NOT NULL, id INT NOT NULL,
              body TEXT NOT NULL DEFAULT 'untitled', deleted_at TIMESTAMP NULL,
              PRIMARY KEY (team, id)
            );
        """)
        code = models["render"](self.snapshot)
        indent = models["indentation"]()
        self.assertIn(f"type NotesRestoreKey = shape(\n{indent}'team' => string,\n{indent}'id' => int,",
                      code["types.hack"])
        self.assertIn(f"type NotesRestoreCreateValues = shape(\n{indent}?'body' => string,", code["types.hack"])
        self.assertIn("restoreOrCreate(NotesRestoreKey $key, NotesRestoreCreateValues $values = shape())",
                      code["NotesQuery.hack"])
        self.assertIn("$attributes['team'] = $key['team'];", code["NotesQuery.hack"])
        self.assertIn("->find($key['team'], $key['id'])", code["NotesQuery.hack"])

        config.write_text(json.dumps({"soft_deletes": True, "skip_insert": True}))
        code = models["render"](self.snapshot)
        self.assertNotIn("function restoreOrCreate", code["NotesQuery.hack"])
        self.assertNotIn("function createOrRestore", code["NotesQuery.hack"])

    def test_timestamp_column_configuration(self):
        code = models["render"](self.snapshot)
        self.assertIn("const bool TIMESTAMPS = false;", code["Notes.hack"])
        self.snapshot.write_text("""
            CREATE TABLE notes (
              id INT NOT NULL PRIMARY KEY,
              created_at DATETIME NOT NULL, updated_at TIMESTAMP NOT NULL,
              revised_at DATETIME NOT NULL
            );
        """)
        code = models["render"](self.snapshot)
        self.assertNotIn("TIMESTAMPS = false", code["Notes.hack"])
        insert, create = code["types.hack"].split("type NotesInsert = shape(")[1].split("type NotesCreateAttributes = shape(")
        self.assertIn("  'created_at' => string", insert)
        self.assertIn("  'updated_at' => string", insert)
        self.assertIn("?'created_at' => string", create)
        self.assertIn("?'updated_at' => string", create)
        self.assertIn("?NotesCreateAttributes $attributes = null", code["Notes.hack"])
        self.assertIn("function create(NotesCreateAttributes $attributes, ?Hacklar\\Executor $db = null)", code["Notes.hack"])
        self.assertIn("function insert(NotesInsert $row, ?Hacklar\\Executor $db = null)", code["Notes.hack"])
        self.assertIn("function upsert(NotesInsert $row, NotesUpdate $changes, ?Hacklar\\Executor $db = null)", code["Notes.hack"])
        self.assertIn("public function upsert(vec<NotesInsert> $rows", code["NotesQuery.hack"])
        self.assertIn("function upsertMany(vec<NotesInsert> $rows", code["Notes.hack"])
        self.assertIn("upsertWithTimestamps(NotesQuery::class, self::fields($row), $update)", code["Notes.hack"])
        config = self.snapshot.with_suffix(".json")
        config.write_text(json.dumps({"timestamps": {"updated_at": "revised_at"}}))
        code = models["render"](self.snapshot)
        self.assertIn("const ?string CREATED_AT = null;", code["Notes.hack"])
        self.assertIn("const ?string UPDATED_AT = 'revised_at';", code["Notes.hack"])
        self.assertIn("?'revised_at' => string", code["types.hack"])
        self.assertNotIn("?'updated_at'", code["types.hack"].split("type NotesUpdate")[0])
        config.write_text(json.dumps({"timestamps": False}))
        code = models["render"](self.snapshot)
        self.assertIn("const bool TIMESTAMPS = false;", code["Notes.hack"])
        self.assertNotIn("NotesCreateAttributes", code["types.hack"])
        for selected in ["created_at", {"updated_at": "missing"}, {"created_at": "id"}]:
            config.write_text(json.dumps({"timestamps": selected}))
            with self.assertRaisesRegex(ValueError, "timestamps must"):
                models["render"](self.snapshot)

    def test_read_only_and_projection(self):
        self.snapshot.with_suffix(".json").write_text(json.dumps({
            "class_name": "NotesView", "skip_insert": True, "skip_update": True,
            "column_sets": {"Preview": ["body", "id"]},
        }))
        code = models["render"](self.snapshot)
        self.assertIn("const vec<string> UPDATE_FIELDS = vec[];", code["NotesViewQuery.hack"])
        self.assertNotIn("function upsert(", code["NotesViewQuery.hack"])
        self.assertNotIn("function upsertMany(", code["NotesView.hack"])
        self.assertNotIn("function update(", code["NotesViewQuery.hack"])
        self.assertNotIn("function insert(", code["NotesView.hack"])
        indent = models["indentation"]()
        self.assertIn(f"type NotesViewPreview = shape(\n{indent}'id' => int,\n{indent}'body' => string", code["types.hack"])
        self.assertIn("function jobModel(", code["NotesView.hack"])
        self.snapshot.write_text("CREATE TABLE notes (id INT NOT NULL, body TEXT NOT NULL);")
        code = models["render"](self.snapshot)
        self.assertNotIn("function jobModel(", code["NotesView.hack"])

    def test_morph_relation_instance_write_policy(self):
        target = self.snapshot.with_name("posts.sql")
        target.write_text("CREATE TABLE posts (post_key INT NOT NULL PRIMARY KEY);")
        self.snapshot.write_text("""
            CREATE TABLE notes (
              id INT NOT NULL PRIMARY KEY, subject_kind VARCHAR(40) NOT NULL,
              subject_key INT NOT NULL
            );
        """)
        sidecar = self.snapshot.with_suffix(".json")
        config = {"morph_to": {"subject": {
            "type": "subject_kind", "key": "subject_key", "targets": {"post": "posts"},
        }}}
        sidecar.write_text(json.dumps(config))
        source = models["render"](self.snapshot)
        self.assertIn("?'post' => (function(PostsQuery): mixed)", source["types.hack"])
        self.assertIn("dict['post' => 'post_key']", source["Notes.hack"])
        self.assertIn("private function assignSubjectTarget(NotesSubject $target)", source["Notes.hack"])
        self.assertNotIn("assignSubjectTarget(null)", source["Notes.hack"])

        config["update_skip_fields"] = ["subject_kind"]
        sidecar.write_text(json.dumps(config))
        source = models["render"](self.snapshot)["Notes.hack"]
        self.assertIn(r"if ($this->exists) throw new \LogicException", source)

        config["skip_insert"] = True
        sidecar.write_text(json.dumps(config))
        source = models["render"](self.snapshot)["Notes.hack"]
        self.assertIn("public function subjectRelation()", source)
        self.assertNotIn("assignSubjectTarget(", source)

    def test_reverse_morph_relation_create_fields_and_read_only_child(self):
        posts = self.snapshot.with_name("posts.sql")
        posts.write_text("CREATE TABLE posts (id INT NOT NULL PRIMARY KEY);")
        posts.with_suffix(".json").write_text(json.dumps({"morph_many": {"notes": {
            "table": "notes", "relation": "subject", "alias": "post",
        }}}))
        self.snapshot.write_text("""
            CREATE TABLE notes (
              id INT NOT NULL PRIMARY KEY, body TEXT NOT NULL,
              subject_type VARCHAR(40) NOT NULL, subject_id INT NOT NULL,
              created_at DATETIME NOT NULL, updated_at DATETIME NOT NULL
            );
        """)
        config = {"morph_to": {"subject": {
            "type": "subject_type", "key": "subject_id", "targets": {"post": "posts"},
        }}}
        sidecar = self.snapshot.with_suffix(".json")
        sidecar.write_text(json.dumps(config))
        child = models["render"](self.snapshot)
        create = child["types.hack"].split("type NotesSubjectCreateAttributes = shape(", 1)[1]
        self.assertIn("?'created_at' => string", create)
        self.assertIn("?'updated_at' => string", create)
        self.assertNotIn("'subject_id'", create)
        parent = models["render"](posts)["Posts.hack"]
        self.assertIn("NotesSubjectCreateAttributes>", parent)
        self.assertIn("Notes::makeWithSubject", parent)

        config["skip_insert"] = True
        sidecar.write_text(json.dumps(config))
        read_only = models["render"](posts)["Posts.hack"]
        self.assertIn("NotesQuery, int, nothing>", read_only)
        self.assertNotIn("makeWithSubject", read_only)

    def test_mass_assignment_configuration(self):
        config = self.snapshot.with_suffix(".json")
        config.write_text(json.dumps({"fillable": ["body"], "guarded": ["owner_id"]}))
        model = models["render"](self.snapshot)["Notes.hack"]
        self.assertIn("return vec['body'];", model)
        self.assertIn("return vec['owner_id'];", model)
        self.assertIn("$this->assignAttributes($attributes)", model)

        config.write_text(json.dumps({"guarded": ["owner_id"]}))
        model = models["render"](self.snapshot)["Notes.hack"]
        self.assertNotIn("function defaultFillable", model)
        self.assertIn("return vec['owner_id'];", model)

        for config_values in [{"fillable": ["unknown"]}, {"guarded": None}, {"guarded": ["*", "body"]}]:
            config.write_text(json.dumps(config_values))
            with self.assertRaisesRegex(ValueError, "must list columns on this table"):
                models["render"](self.snapshot)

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

    def test_table_labels_follow_schema_and_custom_model_names(self):
        pages = self.snapshot.with_name("pages.sql")
        pages.write_text("CREATE TABLE pages (id INT PRIMARY KEY);")
        self.assertEqual(self.run_models().returncode, 0)
        tables = self.root / "generated/Tables.hack"
        self.assertIn(r"TableQuery<Models\PagesQuery> pages", tables.read_text())
        pages.with_suffix(".json").write_text('{"class_name": "Page"}')
        self.assertNotEqual(self.run_models("--table", "pages", "--check").returncode, 0)
        self.assertEqual(self.run_models("--table", "pages").returncode, 0)
        self.assertIn(r"TableQuery<Models\PageQuery> pages", tables.read_text())
        self.assertIn(r"Models\Page::query($db)", tables.read_text())
        self.assertIn(r"Models\Notes::query($db)", tables.read_text())
        pages.unlink()
        self.assertEqual(self.run_models().returncode, 0)
        self.assertNotIn("pages", tables.read_text())

    def test_tables_only_without_formatter_leaves_models_alone(self):
        self.assertEqual(self.run_models("--no-tables").returncode, 0)
        tables = self.root / "generated/Tables.hack"
        self.assertFalse(tables.exists())
        model = self.root / "generated/notes/Notes.hack"
        before = model.read_bytes()
        subprocess.run(
            [self.root / "bin/models", "--tables-only"], check=True,
            env=dict(os.environ, HAKANA_BIN=str(self.root / "missing-hakana")),
        )
        self.assertIn(r"TableQuery<Models\NotesQuery> notes", tables.read_text())
        self.assertEqual(model.read_bytes(), before)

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
            "Types.hack", "TypesFields.hack", "TypesQuery.hack", "TypesRelations.hack", "model_types.hack", custom.name,
        })
        self.assertEqual(self.run_models("--check").returncode, 0)

    def test_has_one_batches_attached_models(self):
        self.snapshot.with_name("profiles.sql").write_text(
            "CREATE TABLE profiles (owner_id BIGINT PRIMARY KEY, title TEXT NOT NULL);"
        )
        self.snapshot.with_suffix(".json").write_text(json.dumps({
            "has_one": {"profile": {"table": "profiles", "local": "owner_id", "foreign": "owner_id"}}
        }))
        model = models["render"](self.snapshot)["Notes.hack"]
        self.assertIn(
            "public function profile(): \\Illuminate\\Database\\Eloquent\\Relations\\HasOne"
            "<ProfilesFields, Profiles, ProfilesRelations, Notes, ProfilesQuery, int, ProfilesOwnerIdCreateAttributes>",
            model,
        )
        self.assertIn("Profiles::makeForOwnerId($this->getConnection(), $attributes", model)
        self.assertIn("function loadProfile", model)
        self.assertIn("Awaitable<dict<int, ?Profiles>>", model)
        self.assertIn("->whereIn(#owner_id", model)

    def test_polymorphic_aliases_and_keys_are_checked(self):
        self.snapshot.write_text(
            "CREATE TABLE notes (id INT PRIMARY KEY, kind VARCHAR(40), subject VARCHAR(40));"
        )
        self.snapshot.with_name("profiles.sql").write_text(
            "CREATE TABLE profiles (id VARCHAR(40) NOT NULL PRIMARY KEY);"
        )
        config_path = self.snapshot.with_suffix(".json")
        relation = {"type": "kind", "key": "subject", "targets": {"member": "profiles"}}
        config_path.write_text(json.dumps({"morph_to": {"owner": relation}}))
        code = models["render"](self.snapshot)
        self.assertIn("type NotesOwner = NotesOwnerMember;", code["types.hack"])
        self.assertNotIn("case type NotesOwner", code["types.hack"])
        self.assertIn("public Profiles $model", code["types.hack"])
        self.assertIn("Awaitable<dict<int, ?NotesOwner>>", code["Notes.hack"])
        self.assertIn("Profiles::query($db)->withAggregate(...$projections)", code["Notes.hack"])
        self.assertIn("$query->callScope($scope)", code["Notes.hack"])
        self.assertIn("(clone $query)->whereIn(#id, $batch)", code["Notes.hack"])
        self.assertIn("?'member' => (function(ProfilesQuery): mixed)", code["types.hack"])
        self.assertIn("NotesOwnerCounts, NotesOwnerConstraints>", code["NotesRelations.hack"])
        self.snapshot.with_name("profiles.sql").write_text(
            "CREATE TABLE profiles (id INT NOT NULL PRIMARY KEY);"
        )
        with self.assertRaisesRegex(ValueError, "matching single primary key"):
            models["render"](self.snapshot)
        relation["targets"] = {"invalid' alias": "profiles"}
        config_path.write_text(json.dumps({"morph_to": {"owner": relation}}))
        with self.assertRaisesRegex(ValueError, "invalid morph alias"):
            models["render"](self.snapshot)

    def test_unsupported_type_is_an_error(self):
        self.snapshot.write_text("CREATE TABLE notes (position POINT);")
        with self.assertRaisesRegex(ValueError, "unsupported SQL type"):
            models["render"](self.snapshot)


if __name__ == "__main__":
    unittest.main()
