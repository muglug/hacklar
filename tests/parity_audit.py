"""Regressions for missing APIs, inherited names and the parity debt gate."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "bin"))
from parity_compare import compare, compare_enum, normalize_type
from parity_source import effective_methods, parse


class SourceTest(unittest.TestCase):
    def test_type_normalization_preserves_union_alternatives(self):
        self.assertEqual(normalize_type("array|string"), "array|string")
        self.assertNotEqual(normalize_type("array|string"), normalize_type("dict<string,int>"))
        self.assertEqual(normalize_type("?int"), normalize_type("int|null"))

    def test_unexpected_method_fingerprint_ignores_trailing_commas(self):
        def findings(signature):
            methods = parse(f"class A {{ public function extra{signature} {{}} }}", "source.hack")["A"]["methods"]
            return compare("A", {}, methods)

        one_line = findings("(vec<string> $names = vec['literal,)']): void")
        multi_line = findings("(\n  vec<string> $names = vec['literal,)',],\n): void")
        different = findings("(vec<string> $names = vec['literal)']): void")
        self.assertEqual(one_line, multi_line)
        self.assertNotEqual(one_line, different)

    def test_inheritance_trait_aliases_and_forwarding_keep_origins(self):
        source = """
            namespace Test;
            class ParentType { public function inherited(int $a): int { return $a; } }
            trait Shared { public function original(): string { return 'public function ghost()'; } }
            class Query { public function where(string $column, mixed $value): this { return $this; } }
            class Child extends ParentType {
              use Shared { original as protected alternate; }
              public function own(): void {}
            }
        """
        symbols = parse(source, "source.php")
        methods, missing = effective_methods("Test\\Child", symbols, {"Test\\Child": ["Test\\Query"]})
        self.assertEqual(missing, [])
        self.assertEqual(set(methods), {"inherited", "original", "alternate", "own", "where"})
        self.assertEqual(methods["inherited"]["origin"], "Test\\ParentType")
        self.assertEqual(methods["alternate"]["origin"], "Test\\Shared")
        self.assertEqual(methods["alternate"]["visibility"], "protected")
        self.assertEqual(methods["where"]["forwarded_from"], "Test\\Query")

    def test_nested_generic_and_callback_parameters_do_not_split(self):
        source = """namespace Test;
          final class A {
            public async function run<T>(
              dict<string, vec<T>> $input,
              (function(shape('a' => int, 'b' => string)): Awaitable<void>) $callback,
              bool $flag = true,
            ): Awaitable<dict<string, T>> { return dict[]; }
          }
        """
        method = parse(source, "source.hack")["Test\\A"]["methods"]["run"]
        self.assertEqual([p["name"] for p in method["parameters"]], ["input", "callback", "flag"])
        self.assertEqual(method["required"], 2)
        self.assertEqual(method["parameters"][2]["default"], "true")
        self.assertEqual(method["return_type"], "Awaitable<dict<string,T>>")

    def test_grouped_hack_imports_resolve_types_and_trait_origins(self):
        shared = parse(r"""namespace Shared;
            interface Contract {}
            trait Behavior { public function inherited(): void {} }
        """, "shared.hack")
        consumer = parse(r"""namespace App;
            use type \Shared\{Contract, Behavior as Source};
            use namespace Tools\{Metadata};
            class Consumer implements Contract {
                use Source;
                public function apply(
                    shape('Contract' => Contract) $input,
                    \Contract $external,
                ): Metadata\Payload {}
            }
        """, "consumer.hack")
        methods, missing = effective_methods(r"App\Consumer", shared | consumer)
        self.assertEqual(missing, [])
        self.assertEqual(methods["inherited"]["origin"], r"Shared\Behavior")
        self.assertEqual(methods["inherited"]["path"], "shared.hack")
        self.assertEqual(methods["apply"]["parameters"][0]["type"], r"shape('Contract'=>Shared\Contract)")
        self.assertEqual(methods["apply"]["parameters"][1]["type"], r"\Contract")
        self.assertEqual(methods["apply"]["return_type"], r"Tools\Metadata\Payload")

    @unittest.skipUnless(shutil.which("php"), "PHP is only required to refresh upstream snapshots")
    def test_grouped_php_imports_preserve_type_names_only(self):
        symbols = parse(r"""<?php
            namespace App;
            use Shared\{Type as Input, Result, function helper, const VALUE};
            class Consumer {
                public function apply(Input $input, helper $callback, VALUE $fallback): Result {}
            }
        """, "consumer.php", "php")
        method = symbols[r"App\Consumer"]["methods"]["apply"]
        self.assertEqual([p["type"] for p in method["parameters"]], [r"Shared\Type", "helper", "VALUE"])
        self.assertEqual(method["return_type"], r"Shared\Result")

    def test_documented_macro_methods_are_not_lost(self):
        symbols = parse("""namespace Test;
          /** @method array validate(array $rules, ...$params) */
          class Request {}
        """, "source.php")
        methods, _ = effective_methods("Test\\Request", symbols)
        self.assertIn("validate", methods)
        self.assertTrue(methods["validate"]["variadic"])

    def test_unbacked_enum_cases_are_compared_by_name(self):
        php = parse("enum Reason { case Empty; }", "source.php")["Reason"]["enum"]
        hack = parse("enum Reason: int { Paused = 1; }", "source.hack")["Reason"]["enum"]
        self.assertEqual(php, {"backing_type": None, "cases": {"Empty": None}})
        self.assertEqual(
            [finding["id"] for finding in compare_enum("Reason", php, hack)],
            ["enum_backing_type:Reason::<enum>", "enum_missing_case:Reason::Empty",
             "enum_unexpected_case:Reason::Paused"],
        )

    @unittest.skipUnless(shutil.which("php"), "PHP is only required to refresh upstream snapshots")
    def test_php_enum_keeps_cases_and_methods(self):
        php = parse('''<?php
          namespace Test;
          enum Reason: string {
            case Empty = 'empty';
            case Paused = "paused";
            public function description(): string {
              switch ($this) {
                case self::Empty: return 'Empty';
                default: return 'Paused';
              }
            }
          }
        ''', "source.php", "php")[r"Test\Reason"]
        hack = parse('''namespace Test;
          enum Reason: string as string {
            Empty = "empty";
            Paused = 'paused';
          }
        ''', "source.hack")[r"Test\Reason"]
        self.assertEqual(php["kind"], "enum")
        self.assertEqual(hack["kind"], "enum")
        self.assertEqual(set(php["methods"]), {"description"})
        self.assertEqual(php["enum"]["cases"], {"Empty": "'empty'", "Paused": '"paused"'})
        self.assertEqual(compare_enum(r"Test\Reason", php["enum"], hack["enum"]), [])

    @unittest.skipUnless(shutil.which("php"), "PHP is only required to refresh upstream snapshots")
    def test_php_tokenizer_ignores_heredoc_bodies_and_parameter_attributes(self):
        source = '''<?php
          namespace Test;
          class A {
            public function real(#[SensitiveParameter] string $key = 'x'): string {
              return <<<TEXT
                class Fake { public function ghost() {} }
              TEXT;
            }
          }
        '''
        symbols = parse(source, "source.php", "php")
        self.assertEqual(set(symbols), {"Test\\A"})
        method = symbols["Test\\A"]["methods"]["real"]
        self.assertEqual(method["parameters"][0]["name"], "key")
        self.assertEqual(method["parameters"][0]["type"], "string")


class GateTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / "bin").mkdir()
        for name in ["laravel-parity", "parity_source.py", "parity_snapshot.py", "parity_compare.py", "parity-tokenize.php"]:
            shutil.copy(ROOT / "bin" / name, self.root / "bin" / name)
        self.source = self.root / "src/Hacklar/A.hack"
        self.source.parent.mkdir(parents=True)
        self.source.write_text("namespace Hacklar; final class A { public function present(bool $flag = true): string { return 'ok'; } }")
        php = "namespace Illuminate; class A { public function present(bool $flag = true): string {} public function missing(): void {} }"
        snapshot = {"format": 1, "repository": "laravel/framework", "revision": "1" * 40,
                    "files": {}, "symbols": parse(php, "src/Illuminate/A.php"), "missing_sources": []}
        self.snapshot = self.root / "laravel-parity-upstream.json"
        self.snapshot.write_text(json.dumps(snapshot))
        self.manifest = {"repository": "laravel/framework", "revision": "1" * 40, "exceptions": [],
            "upstream_snapshot_sha256": hashlib.sha256(self.snapshot.read_bytes()).hexdigest(),
            "classes": {"Illuminate\\A": {"hack": "src/Hacklar/A.hack", "php": "src/Illuminate/A.php"}}}
        (self.root / "laravel-parity.json").write_text(json.dumps(self.manifest))
        self.assertEqual(self.run_audit("--write-baseline").returncode, 0)

    def run_audit(self, *args):
        return subprocess.run([sys.executable, self.root / "bin/laravel-parity", *args],
                              text=True, capture_output=True)

    def test_known_debt_is_visible_and_strict_check_fails(self):
        run = self.run_audit("--check", "--report")
        self.assertEqual(run.returncode, 0, run.stderr)
        report = json.loads(run.stdout)
        self.assertFalse(report["summary"]["behavioral_parity_certified"])
        self.assertEqual(report["mapped"][0]["missing_methods"], ["missing"])
        self.assertEqual(self.run_audit("--strict").returncode, 1)

    def test_both_namespace_filter_names_preserve_source_provenance(self):
        upstream = json.loads(self.run_audit("--check", "--report", "--class", r"Illuminate\A").stdout)
        local = json.loads(self.run_audit("--check", "--report", "--class", r"Hacklar\A").stdout)
        self.assertEqual(upstream, local)
        mapped, = local["mapped"]
        self.assertEqual(mapped["class"], r"Illuminate\A")
        self.assertEqual(mapped["hack_class"], r"Hacklar\A")
        self.assertEqual(mapped["hack"], "src/Hacklar/A.hack")
        self.assertTrue(mapped["php"].endswith("/src/Illuminate/A.php"))

    def test_pinned_class_name_in_local_namespace_is_compared_without_renaming_extensions(self):
        php = r"""namespace Illuminate;
            class A {
                public function reference(\Illuminate\A $value): \Illuminate\A {}
                public function extension(): \Illuminate\A {}
            }"""
        snapshot = json.loads(self.snapshot.read_text())
        snapshot["symbols"] = parse(php, "src/Illuminate/A.php")
        self.snapshot.write_text(json.dumps(snapshot))
        self.manifest["upstream_snapshot_sha256"] = hashlib.sha256(self.snapshot.read_bytes()).hexdigest()
        (self.root / "laravel-parity.json").write_text(json.dumps(self.manifest))
        self.source.write_text(r"""namespace Hacklar;
            final class A {
                public function reference(\Hacklar\A $value): \Hacklar\A {}
                public function extension(): \Hacklar\LocalExtension {}
            }""")
        report = json.loads(self.run_audit("--report").stdout)
        mapped, = report["mapped"]
        self.assertEqual(mapped["extension_dependencies"], [r"\Hacklar\LocalExtension"])
        self.assertEqual(len(mapped["findings"]), 1)
        self.assertEqual(mapped["findings"][0]["id"], r"return_type:Illuminate\A::extension")
        self.assertEqual(mapped["signatures"]["extension"]["hack"]["origin"], r"Hacklar\A")
        self.assertEqual(mapped["signatures"]["extension"]["php"]["origin"], r"Illuminate\A")

    def test_default_change_is_a_regression(self):
        self.source.write_text(self.source.read_text().replace("= true", "= false"))
        run = self.run_audit("--check")
        self.assertEqual(run.returncode, 1)
        self.assertIn("parameter_default:Illuminate\\A::present", run.stdout)

    def test_return_type_and_staticness_are_checked(self):
        self.source.write_text(self.source.read_text().replace("function present", "static function present").replace(": string", ": int"))
        run = self.run_audit("--check")
        self.assertEqual(run.returncode, 1)
        self.assertIn("return_type:Illuminate\\A::present", run.stdout)
        self.assertIn("static:Illuminate\\A::present", run.stdout)

    def test_missing_parameters_do_not_invent_reference_differences(self):
        self.source.write_text("namespace Hacklar; final class A { public function present(): string {} }")
        report = json.loads(self.run_audit("--report").stdout)
        kinds = {x["kind"] for x in report["mapped"][0]["findings"]}
        self.assertIn("parameter_count", kinds)
        self.assertNotIn("parameter_by_reference", kinds)

    def test_new_missing_method_is_a_regression(self):
        self.source.write_text("namespace Hacklar; final class A {}")
        run = self.run_audit("--check")
        self.assertEqual(run.returncode, 1)
        self.assertIn("missing_method:Illuminate\\A::present", run.stdout)

    def test_resolved_debt_must_be_removed_from_the_baseline(self):
        self.source.write_text(self.source.read_text().replace("return 'ok';", "return 'ok';")[:-1] + " public function missing(): void {} }")
        run = self.run_audit("--check")
        self.assertEqual(run.returncode, 1)
        self.assertIn("Resolved; refresh the baseline", run.stdout)
        self.assertEqual(self.run_audit("--write-baseline").returncode, 0)
        self.assertEqual(self.run_audit("--check", "--strict").returncode, 0)

    def test_extra_core_declaration_cannot_hide_in_a_mapped_file(self):
        self.source.write_text(self.source.read_text() + " final class Hidden {}")
        run = self.run_audit("--write-baseline")
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("unmapped core declaration Hacklar\\Hidden", run.stderr)

    def test_enum_case_regressions_are_visible_in_the_gate(self):
        php_source = """namespace Illuminate;
          enum A: string {
            case Removed = 'removed';
            case Changed = 'expected';
            public function description(): string {}
          }
        """
        snapshot = json.loads(self.snapshot.read_text())
        snapshot["symbols"] = parse(php_source, "src/Illuminate/A.php")
        self.snapshot.write_text(json.dumps(snapshot))
        self.manifest["upstream_snapshot_sha256"] = hashlib.sha256(self.snapshot.read_bytes()).hexdigest()
        (self.root / "laravel-parity.json").write_text(json.dumps(self.manifest))
        self.source.write_text("namespace Hacklar; enum A: string { Removed = 'removed'; Changed = 'expected'; }")
        self.assertEqual(self.run_audit("--write-baseline").returncode, 0)
        self.assertEqual(self.run_audit("--check").returncode, 0)

        self.source.write_text("namespace Hacklar; enum A: int { Changed = 1; Added = 2; }")
        run = self.run_audit("--check", "--report")
        self.assertEqual(run.returncode, 1)
        report = json.loads(run.stdout)
        self.assertEqual(report["summary"]["new_or_changed_findings"], 4)
        mapped = report["mapped"][0]
        self.assertEqual(set(mapped["signatures"]), {"description"})
        self.assertEqual(mapped["missing_methods"], ["description"])
        self.assertEqual(mapped["enum"]["hack"], {"backing_type": "int", "cases": {"Changed": "1", "Added": "2"}})
        findings = {item["kind"]: item["method"] for item in mapped["findings"]}
        self.assertEqual(findings, {"missing_method": "description", "enum_backing_type": "<enum>",
                                   "enum_case_value": "Changed", "enum_missing_case": "Removed",
                                   "enum_unexpected_case": "Added"})

    def test_tampered_snapshot_fails_before_comparing(self):
        self.snapshot.write_text(self.snapshot.read_text() + " ")
        run = self.run_audit("--check")
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("snapshot checksum differs", run.stderr)


if __name__ == "__main__":
    unittest.main()
