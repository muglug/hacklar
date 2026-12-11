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
from parity_compare import Context, compare, compare_enum, display_type, types_match
from parity_source import doc_tags, effective_methods, parse


class SourceTest(unittest.TestCase):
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

    def test_a_variadic_inside_a_callback_type_does_not_make_the_parameter_variadic(self):
        source = """namespace Test;
          final class A {
            public function mapSpread<T>((function(mixed...): T) $callback, int ...$rest): void {}
            public function byRef(array &$values, string &...$more): void {}
          }
        """
        methods = parse(source, "source.hack")["Test\\A"]["methods"]
        callback, rest = methods["mapSpread"]["parameters"]
        self.assertFalse(callback["variadic"])
        self.assertEqual(callback["type"], "(function(mixed...):T)")
        self.assertEqual(methods["mapSpread"]["required"], 1)
        self.assertTrue(rest["variadic"])
        self.assertEqual(rest["type"], "int")
        values, more = methods["byRef"]["parameters"]
        self.assertTrue(values["by_reference"])
        self.assertFalse(values["variadic"])
        self.assertTrue(more["by_reference"] and more["variadic"])
        self.assertEqual(more["type"], "string")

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
        self.assertEqual(methods["apply"]["parameters"][0]["type"], r"shape('Contract'=>\Shared\Contract)")
        self.assertEqual(methods["apply"]["parameters"][1]["type"], r"\Contract")
        self.assertEqual(methods["apply"]["return_type"], r"\Tools\Metadata\Payload")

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
        self.assertEqual([p["type"] for p in method["parameters"]], [r"\Shared\Type", "helper", "VALUE"])
        self.assertEqual(method["return_type"], r"\Shared\Result")

    def test_phpdoc_types_span_lines_and_callable_parameters(self):
        params, returns, templates = doc_tags("""/**
         * @template TKey of array-key
         * @template-covariant TValue
         * @param  callable(int $signal): void  $callback  The handler.
         * @param  mixed  ...$values
         * @param  array{
         *     name: string,
         *     age?: int
         * }  $person
         * @return array<string, mixed> The result.
         */""")
        self.assertEqual(params, {"callback": "callable(int $signal): void", "values": "mixed",
                                  "person": "array{ name: string, age?: int }"})
        self.assertEqual(returns, "array<string, mixed>")
        self.assertEqual(templates, [["TKey", "array-key"], ["TValue", None]])

    def test_hack_generics_finality_and_where_constraints(self):
        symbols = parse("""namespace Test;
          final class Box<Tk as arraykey, +Tv> {
            public function map<<<__Enforceable>> reify T, Tu as Tv>(T $x): Awaitable<int> where Tv as int {}
          }
        """, "source.hack")
        node = symbols["Test\\Box"]
        method = node["methods"]["map"]
        self.assertTrue(node["final"])
        self.assertEqual(method["generics"], [["T", None], ["Tu", "Tv"]])
        self.assertEqual(node["generics"], [["Tk", "arraykey"], ["Tv", None]])
        inherited, _ = effective_methods("Test\\Box", symbols)
        self.assertEqual(inherited["map"]["class_generics"], [["Tk", "arraykey"], ["Tv", None]])
        self.assertEqual(method["return_type"], "Awaitable<int>")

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


def method(origin="Test\\Thing", generics=(), class_generics=(), **extra):
    return {"origin": origin, "generics": [list(g) for g in generics],
            "class_generics": [list(g) for g in class_generics], **extra}


class TypeTest(unittest.TestCase):
    """The audit table in bin/parity_compare.py: sound translations match, real differences do not."""

    def same(self, php, hack, parameter=True, php_method=None, hack_method=None, **options):
        context = Context("Test\\Thing", php_method or method(), hack_method or method(), **options)
        context.parameter = parameter
        return types_match(php, hack, context)

    def assertSound(self, php, hack, **options):
        self.assertTrue(self.same(php, hack, **options), f"{php} -> {hack} should be a sound translation")

    def assertDifferent(self, php, hack, **options):
        self.assertFalse(self.same(php, hack, **options), f"{php} -> {hack} should stay a finding")

    def test_scalar_spellings_and_refinements(self):
        for php, hack in [("integer", "int"), ("boolean", "bool"), ("double", "float"), ("true|false", "bool"),
                          ("non-empty-string", "string"), ("numeric-string", "string"), ("positive-int", "int"),
                          ("int<0, max>", "int"), ("'asc'|'desc'", "string"), ("1|2|3", "int"),
                          ("never", "noreturn"), ("\\Throwable", "Throwable")]:
            self.assertSound(php, hack)
        self.assertDifferent("string", "int")
        self.assertDifferent("numeric", "num")
        self.assertDifferent("'v'|'vv'|Symfony\\Output::VERBOSITY_*|null", "?arraykey")

    def test_unions_and_nullability(self):
        self.assertSound("int|string", "arraykey")
        self.assertSound("array-key|null", "?arraykey")
        self.assertSound("float|int", "num")
        self.assertSound("?int", "int|null")
        self.assertSound("string|null", "?string")
        self.assertSound("mixed|null", "mixed")
        self.assertSound("mixed", "?nonnull")
        self.assertSound("mixed", "nonnull", parameter=False)
        self.assertDifferent("mixed", "nonnull")
        self.assertDifferent("string", "arraykey")
        self.assertDifferent("int|string", "string")
        self.assertDifferent("string", "?string", parameter=False)
        self.assertDifferent("string|null", "string")
        self.assertDifferent("UnitEnum|string", "string")
        self.assertDifferent("mixed", "string", parameter=False)
        self.assertDifferent("int", "mixed")

    def test_static_self_and_forwarding(self):
        self.assertSound("$this", "this", parameter=False)
        self.assertSound("static", "this", parameter=False)
        self.assertSound("self", "this", parameter=False)
        self.assertSound("Thing", "this", parameter=False)
        self.assertSound("self", "Test\\Thing", parameter=False)
        self.assertDifferent("static", "Thing", parameter=False)
        self.assertSound("static", "Thing", parameter=False, hack_final=True)
        self.assertDifferent("static", "Test\\Other", parameter=False, hack_final=True)
        self.assertDifferent("$this", "void", parameter=False)
        collection = method(class_generics=[("TKey", None), ("TValue", None)], generics=[("TOther", None)])
        hack_collection = method(class_generics=[("Tk", None), ("Tv", None)])
        self.assertSound("static<TKey, TValue>", "this", parameter=False, php_method=collection,
                         hack_method=hack_collection)
        self.assertDifferent("static<TKey, TOther>", "Thing<Tk, Tv>", parameter=False, php_method=collection,
                             hack_method=hack_collection, hack_final=True)
        self.assertDifferent("static<int, static<TKey, TValue>>", "this", parameter=False,
                             php_method=collection, hack_method=hack_collection)
        forwarded = method("Test\\Query", forwarded_from="Test\\Builder")
        self.assertSound("$this", "Test\\Builder<TFields>", parameter=False, php_method=forwarded,
                         static_target="Test\\Builder")
        self.assertDifferent("$this", "this", parameter=False, php_method=forwarded, static_target="Test\\Builder")
        self.assertSound("$this", "this", parameter=False, php_method=forwarded)
        self.assertDifferent("Test\\Query", "this", parameter=False, php_method=forwarded)

    def test_callables_and_class_strings(self):
        for php in ["callable", "Closure", "\\Closure(int): string", "callable(string $x): bool",
                    "Closure(): (array<int>|string)"]:
            self.assertSound(php, "(function(int): string)")
        self.assertSound("(Closure(TValue): mixed)|null", "?(function(int): mixed)")
        self.assertDifferent("\\Closure(): mixed|null", "(function(): mixed)")
        self.assertDifferent("callable|string", "(function(): void)")
        self.assertDifferent("callable", "HackCompat\\Console\\SignalHandler")
        self.assertSound("class-string", "classname<T>", hack_method=method(generics=[("T", None)]))
        self.assertSound("class-string<Test\\Model>", "classname<Test\\Model>")
        self.assertSound("class-string<Test\\Model>", "class<Test\\Model>")
        self.assertDifferent("class-string<Test\\Model>", "classname<nonnull>")
        self.assertDifferent("string", "classname<Test\\Model>")

    def test_arrays_compare_documented_elements(self):
        for hack in ["vec<string>", "dict<string, int>", "keyset<int>", "shape('a' => int)", "(int, string)",
                     "KeyedContainer<arraykey, mixed>", "Container<int>"]:
            self.assertSound("array", hack)
        self.assertSound("array<string, mixed>", "dict<string, mixed>")
        self.assertSound("array<int, string>", "vec<string>")
        self.assertSound("string[]", "vec<string>")
        self.assertSound("array<string>", "keyset<string>")
        self.assertSound("list<string>", "vec<string>")
        self.assertSound("non-empty-list<int>", "vec<int>")
        self.assertSound("array{a: int, b?: string}", "shape('a' => int, ?'b' => string)")
        self.assertSound("array{int, string}", "(int, string)")
        self.assertSound("(int|string)[]", "vec<arraykey>")
        self.assertDifferent("array<string, mixed>", "vec<string>")
        self.assertDifferent("array<string, mixed>", "dict<arraykey, mixed>")
        self.assertDifferent("array<int, string>", "vec<arraykey>")
        self.assertDifferent("list<string>", "dict<int, string>")
        self.assertDifferent("array{a: int}", "shape('a' => string)")
        self.assertDifferent("array{a: int}", "shape(?'a' => int)")
        self.assertDifferent("array", "Traversable<mixed>")
        self.assertDifferent("array|string", "vec<string>")
        self.assertDifferent("Illuminate\\Contracts\\Support\\Arrayable|array", "vec<string>")
        self.assertDifferent("array", "TInsert", hack_method=method(class_generics=[("TInsert", None)]))

    def test_iterables(self):
        self.assertSound("iterable", "Traversable<mixed>")
        self.assertSound("iterable<string>", "Traversable<string>")
        self.assertSound("iterable<string>", "KeyedTraversable<int, string>")
        self.assertSound("iterable<int, string>", "KeyedTraversable<int, string>")
        self.assertSound("\\Traversable", "KeyedTraversable<arraykey, mixed>")
        self.assertDifferent("iterable", "vec<string>")
        self.assertDifferent("iterable", "(int, int)")
        self.assertDifferent("iterable<int, string>", "Traversable<string>")
        self.assertDifferent("iterable<int, string>", "KeyedContainer<int, string>")

    def test_generic_arguments_and_relative_names(self):
        self.assertSound("Test\\Collection", "Test\\Collection<int, string>")
        self.assertSound("Test\\Builder<*>", "Test\\Builder<TModel>")
        self.assertSound("Test\\Collection<int, string>", "Collection<int, string>")
        self.assertSound("Collection", "Test\\Collection<int, string>")
        self.assertDifferent("Test\\Collection<int, string>", "Test\\Collection<int, int>")
        self.assertDifferent("Test\\Collection<int, string>", "Test\\Collection")
        self.assertDifferent("Test\\Collection", "Other\\Collection")
        self.assertDifferent("Symfony\\InputInterface", "Illuminate\\Console\\CommandInput")

    def test_awaitable_is_the_async_return(self):
        self.assertSound("string", "Awaitable<string>", parameter=False)
        self.assertDifferent("string", "Awaitable<?string>", parameter=False)
        self.assertDifferent("string", "Awaitable<string>")
        self.assertDifferent("array<int>", "vec<Awaitable<int>>", parameter=False)

    def test_type_parameters(self):
        php = method(generics=[("TReturn", None), ("TKey", "array-key")])
        hack = method(generics=[("T", None), ("Tk", "arraykey")])
        context = Context("Test\\Thing", php, hack)
        self.assertTrue(types_match("TReturn", "T", context))
        self.assertTrue(types_match("array<TKey, TReturn>", "dict<Tk, T>", context))
        self.assertFalse(types_match("TKey", "T", context))
        self.assertTrue(self.same("mixed", "T", php_method=php, hack_method=hack))
        self.assertFalse(self.same("mixed", "Tk", php_method=php, hack_method=hack))
        self.assertTrue(self.same("TReturn", "mixed", php_method=php, hack_method=hack))
        self.assertFalse(self.same("TReturn", "mixed", parameter=False, php_method=php, hack_method=hack))
        self.assertFalse(self.same("TKey", "mixed", php_method=php, hack_method=hack))
        self.assertTrue(self.same("(Closure($this): TReturn)|TReturn|null", "mixed", php_method=php, hack_method=hack))
        self.assertFalse(self.same("TReturn", "string", php_method=php, hack_method=hack))

    def test_class_type_parameters(self):
        php = method(class_generics=[("TKey", "array-key"), ("TValue", None)])
        hack = method(class_generics=[("Tk", "arraykey"), ("Tv", None)])
        self.assertTrue(self.same("TValue", "Tv", php_method=php, hack_method=hack))
        self.assertFalse(self.same("TKey", "Tv", php_method=php, hack_method=hack))
        self.assertFalse(self.same("mixed", "Tv", php_method=php, hack_method=hack))
        self.assertFalse(self.same("TValue", "mixed", php_method=php, hack_method=hack))
        # Lists of different lengths: one renaming must hold for the whole class.
        shared = {}
        php = method(class_generics=[("TRelated", None), ("TDeclaring", None)])
        hack = method(class_generics=[("TFields", None), ("TModel", None), ("TParent", None)])
        self.assertTrue(self.same("TRelated", "TModel", php_method=php, hack_method=hack, class_renaming=shared))
        self.assertFalse(self.same("TRelated", "TParent", php_method=php, hack_method=hack, class_renaming=shared))
        self.assertTrue(self.same("TDeclaring", "TParent", php_method=php, hack_method=hack, class_renaming=shared))

    def test_unparsed_types_only_match_themselves(self):
        self.assertDifferent("($key is null ? array : mixed)", "mixed", parameter=False)
        self.assertDifferent("A&B", "A")
        self.assertEqual(display_type("\\Foo\\Bar<int,  \\Baz>|null"), "Foo\\Bar<int, Baz>|null")

    def test_compare_reports_display_types_and_uses_doc_types(self):
        php = {"m": {"origin": "Test\\Thing", "visibility": "public", "static": False, "required": 1,
                     "variadic": False, "parameters": [{"name": "items", "type": "array", "default": None,
                     "by_reference": False, "doc_type": "array<string, int>"}], "return_type": "",
                     "doc_return": "static", "signature": "function m(array $items)"}}
        hack = {"m": {"origin": "Test\\Thing", "visibility": "public", "static": False, "required": 1,
                      "variadic": False, "parameters": [{"name": "items", "type": "vec<int>", "default": None,
                      "by_reference": False}], "return_type": "this", "signature": ""}}
        findings = compare("Test\\Thing", php, hack)
        self.assertEqual([(f["kind"], f["expected"], f["actual"]) for f in findings],
                         [("parameter_type_0", "array<string, int>", "vec<int>")])


class GateTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / "bin").mkdir()
        for name in ["laravel-parity", "parity_source.py", "parity_snapshot.py", "parity_compare.py", "parity-tokenize.php"]:
            shutil.copy(ROOT / "bin" / name, self.root / "bin" / name)
        self.source = self.root / "src/Illuminate/A.hack"
        self.source.parent.mkdir(parents=True)
        self.source.write_text("namespace Illuminate; final class A { public function present(bool $flag = true): string { return 'ok'; } }")
        php = "namespace Illuminate; class A { public function present(bool $flag = true): string {} public function missing(): void {} }"
        self.omissions = self.root / "parity/method-omissions.tsv"
        self.omissions.parent.mkdir()
        self.omissions.write_text("Illuminate\\A::missing\tleft out on purpose\n")
        snapshot = {"format": 1, "repository": "laravel/framework", "revision": "1" * 40,
                    "files": {}, "symbols": parse(php, "src/Illuminate/A.php"), "missing_sources": []}
        self.snapshot = self.root / "laravel-parity-upstream.json"
        self.snapshot.write_text(json.dumps(snapshot))
        self.manifest = {"repository": "laravel/framework", "revision": "1" * 40, "exceptions": [],
            "upstream_snapshot_sha256": hashlib.sha256(self.snapshot.read_bytes()).hexdigest(),
            "classes": {"Illuminate\\A": {"hack": "src/Illuminate/A.hack", "php": "src/Illuminate/A.php"}}}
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

    def test_missing_method_without_a_reason_fails_the_check(self):
        self.omissions.write_text("")
        run = self.run_audit("--check")
        self.assertEqual(run.returncode, 1)
        self.assertIn("Missing method without a recorded reason: Illuminate\\A::missing", run.stdout)

    def test_stale_omission_fails_the_check(self):
        self.omissions.write_text("Illuminate\\A::missing\tleft out\nIlluminate\\A::present\tleft out\n")
        run = self.run_audit("--check")
        self.assertEqual(run.returncode, 1)
        self.assertIn("Recorded omission is no longer missing: Illuminate\\A::present", run.stdout)

    def test_only_dynamic_dispatch_and_macros_are_runtime_magic(self):
        self.use_php("""namespace Illuminate; class A {
            public function present(bool $flag = true): string {} public function missing(): void {}
            public function __call($method, $parameters) {} public function __get($key) {}
            public static function macro($name, $macro) {} public function __construct() {}
            public function __invoke() {} public function __serialize(): array {} }""")
        run = self.run_audit("--check")
        self.assertEqual(run.returncode, 1)
        for method in ["__construct", "__invoke", "__serialize"]:
            self.assertIn(f"Missing method without a recorded reason: Illuminate\\A::{method}", run.stdout)
        for method in ["__call", "__get", "macro"]:
            self.assertNotIn(f"recorded reason: Illuminate\\A::{method}", run.stdout)
        self.assertIn("3 excluded as runtime magic", run.stdout)

    def test_comment_lines_in_method_omissions_are_ignored(self):
        self.omissions.write_text("# a marker\nIlluminate\\A::missing\tleft out on purpose\n")
        run = self.run_audit("--check")
        self.assertEqual(run.returncode, 0, run.stdout)
        self.assertNotIn("# a marker", run.stdout)

    def test_upstream_classes_without_a_port_are_recorded_or_reported(self):
        snapshot = json.loads(self.snapshot.read_text())
        snapshot["inventory"] = {name: {"kind": "class", "path": f"src/{name}.php"} for name in
                                 ["Illuminate\\A", "Illuminate\\B", "Illuminate\\Blade\\C", "Illuminate\\D"]}
        self.snapshot.write_text(json.dumps(snapshot))
        self.manifest["upstream_snapshot_sha256"] = hashlib.sha256(self.snapshot.read_bytes()).hexdigest()
        (self.root / "laravel-parity.json").write_text(json.dumps(self.manifest))
        omissions = self.root / "parity/class-omissions.tsv"
        omissions.write_text("# comment\nIlluminate\\B\tleft out\nIlluminate\\Blade\\*\tnamespace left out\n")
        run = self.run_audit("--check")
        # A mapped class needs no entry; a class or namespace entry records one;
        # an unported class with neither is listed.
        self.assertIn("Upstream classes without a port: 2 with a recorded reason, 1 without a reason; 0 stale", run.stdout)
        self.assertEqual(run.returncode, 1, run.stdout)
        self.assertIn("Upstream class without a port or a recorded reason: Illuminate\\D", run.stdout)
        omissions.write_text("Illuminate\\A\tmapped now\nIlluminate\\B\tleft out\nIlluminate\\Blade\\*\tleft out\nIlluminate\\D\tleft out\n")
        run = self.run_audit("--check")
        self.assertEqual(run.returncode, 1, run.stdout)
        self.assertIn("Recorded class omission is stale: Illuminate\\A", run.stdout)

    def test_upstream_test_files_are_ported_or_skipped_with_a_reason(self):
        snapshot = json.loads(self.snapshot.read_text())
        snapshot["test_inventory"] = ["A/PortedTest.php", "A/SkippedTest.php", "Blade/OneTest.php", "A/MissingTest.php"]
        self.snapshot.write_text(json.dumps(snapshot))
        self.manifest["upstream_snapshot_sha256"] = hashlib.sha256(self.snapshot.read_bytes()).hexdigest()
        (self.root / "laravel-parity.json").write_text(json.dumps(self.manifest))
        (self.root / "tests/laravel/A").mkdir(parents=True)
        (self.root / "tests/laravel/A/PortedTest.hack").write_text("")
        skips = self.root / "parity/test-skips.tsv"
        skips.write_text("A/SkippedTest.php\tleft out\nBlade/*\tdirectory left out\n")
        run = self.run_audit("--check")
        # A ported file needs no entry; a file or directory entry records a
        # skip; a file with neither fails the check and is listed.
        self.assertEqual(run.returncode, 1, run.stdout)
        self.assertIn("Upstream test files: 1 ported, 2 skipped with a recorded reason, 1 with neither; 0 stale", run.stdout)
        self.assertIn("Upstream test file neither ported nor skipped with a reason: A/MissingTest.php", run.stdout)
        skips.write_text("A/PortedTest.php\tported now\nA/SkippedTest.php\tleft out\nBlade/*\tleft out\nA/MissingTest.php\tleft out\n")
        run = self.run_audit("--check")
        self.assertEqual(run.returncode, 1, run.stdout)
        self.assertIn("Recorded test skip is stale: A/PortedTest.php", run.stdout)

    def use_php(self, php):
        snapshot = json.loads(self.snapshot.read_text())
        snapshot["symbols"] = parse(php, "src/Illuminate/A.php")
        self.snapshot.write_text(json.dumps(snapshot))
        self.manifest["upstream_snapshot_sha256"] = hashlib.sha256(self.snapshot.read_bytes()).hexdigest()
        (self.root / "laravel-parity.json").write_text(json.dumps(self.manifest))

    def test_signature_findings_are_explained_by_rule_or_reason_or_unresolved(self):
        self.use_php("""namespace Illuminate; class A {
            public function present(mixed $flag = true): string {}
            public function count(): int {}
            public function missing(): void {} }""")
        self.source.write_text("""namespace Illuminate; final class A {
            public function present(bool $flag = true): int { return 1; }
            public function count(): string { return ''; } }""")
        reasons = self.root / "parity/signature-reasons.tsv"
        reasons.write_text("return_type:Illuminate\\A::present\tthe typed design returns a count\n")
        self.assertEqual(self.run_audit("--write-baseline").returncode, 0)
        run = self.run_audit("--check")
        # An unresolved signature finding fails the check and is listed.
        self.assertEqual(run.returncode, 1, run.stdout)
        self.assertIn("Unresolved signature finding: return_type:Illuminate\\A::count", run.stdout)
        self.assertIn("4 unresolved structural findings", run.stdout)
        self.assertIn("Signature findings: 1 explained by rule, 1 explained by a recorded reason, 1 unresolved", run.stdout)
        self.assertIn("Behavioral parity is not certified", run.stdout)
        summary = json.loads(self.run_audit("--report").stdout)["summary"]
        self.assertEqual(summary["signature_findings_explained_by_rule"], {"parameter_narrowed_from_mixed": 1})
        self.assertEqual(summary["signature_findings_explained_by_reason"], {"return_type": 1})
        self.assertEqual(summary["signature_findings_unresolved"], {"return_type": 1})
        self.assertEqual(summary["signature_findings_by_kind"]["return_type"], {"reason": 1, "unresolved": 1})
        reasons.write_text(reasons.read_text() + "static:Illuminate\\A::present\tno longer differs\n")
        run = self.run_audit("--check")
        self.assertEqual(run.returncode, 1)
        self.assertIn("Recorded signature reason matches no finding: static:Illuminate\\A::present", run.stdout)

    def test_reasons_recorded_on_the_declaring_origin_cover_inheritors(self):
        self.use_php("""namespace Illuminate; trait T { public function count(): int {} }
            class A { use T; public function present(bool $flag = true): string {} public function missing(): void {} }""")
        self.source.write_text("""namespace Illuminate; final class A {
            public function present(bool $flag = true): string { return ''; }
            public function count(): string { return ''; } }""")
        (self.root / "parity/signature-reasons.tsv").write_text("return_type:Illuminate\\T::count\treason\n")
        summary = json.loads(self.run_audit("--report").stdout)["summary"]
        self.assertEqual(summary["signature_findings_explained_by_reason"], {"return_type": 1})
        self.assertEqual(summary["stale_signature_reasons"], [])

    def test_a_reason_for_a_hack_only_method_covers_overrides_below_it(self):
        self.use_php("namespace Illuminate; class A { public function present(bool $flag = true): string {} "
                     "public function missing(): void {} }")
        (self.root / "src/Illuminate/Base.hack").write_text(
            "namespace Illuminate; abstract class Base { abstract public function register(): void; }")
        self.source.write_text("namespace Illuminate; final class A extends Base { "
                               "public function present(bool $flag = true): string { return ''; } "
                               "public function register(): void {} public function other(): void {} }")
        (self.root / "parity/signature-reasons.tsv").write_text("unexpected_method:Illuminate\\Base::register\treason\n")
        summary = json.loads(self.run_audit("--report").stdout)["summary"]
        self.assertEqual(summary["signature_findings_explained_by_reason"], {"unexpected_method": 1})
        self.assertEqual(summary["signature_findings_unresolved"], {"unexpected_method": 1})
        self.assertEqual(summary["stale_signature_reasons"], [])

    def test_a_method_inherited_from_a_mapped_upstream_declaration_is_explained(self):
        php = ("namespace Illuminate; trait T { public function shared(): void {} protected function guarded(): void {} }"
               " class A { public function present(bool $flag = true): string {} public function missing(): void {} }")
        snapshot = json.loads(self.snapshot.read_text())
        snapshot["symbols"] = parse(php, "src/Illuminate/A.php")
        snapshot["symbols"]["Illuminate\\T"]["path"] = "src/Illuminate/T.php"
        self.snapshot.write_text(json.dumps(snapshot))
        self.manifest["upstream_snapshot_sha256"] = hashlib.sha256(self.snapshot.read_bytes()).hexdigest()
        self.manifest["classes"]["Illuminate\\T"] = {"hack": "src/Illuminate/T.hack", "php": "src/Illuminate/T.php"}
        (self.root / "laravel-parity.json").write_text(json.dumps(self.manifest))
        (self.root / "src/Illuminate/T.hack").write_text(
            "namespace Illuminate; trait T { public function shared(): void {} public function guarded(): void {}"
            " public function extra(): void {} }")
        self.source.write_text("namespace Illuminate; final class A { use T; "
                               "public function present(bool $flag = true): string { return ''; } }")
        summary = json.loads(self.run_audit("--report").stdout)["summary"]
        # A reaches T::shared through a trait its PHP class does not use; T's
        # own comparison checks it. A changed visibility or a Hack-only method stays visible.
        self.assertEqual(summary["signature_findings_explained_by_rule"], {"inherited_upstream_method": 1})
        self.assertEqual(summary["signature_findings_unresolved"], {"unexpected_method": 3, "visibility": 1})

    def test_an_upstream_method_declared_higher_in_hack_is_explained(self):
        php = ("namespace Illuminate; trait T { } class A { use T; public function present(bool $flag = true): string {} "
               "public function missing(): void {} public function shared(): void {} protected function guarded(): void {} }")
        snapshot = json.loads(self.snapshot.read_text())
        snapshot["symbols"] = parse(php, "src/Illuminate/A.php")
        snapshot["symbols"]["Illuminate\\T"]["path"] = "src/Illuminate/T.php"
        self.snapshot.write_text(json.dumps(snapshot))
        self.manifest["upstream_snapshot_sha256"] = hashlib.sha256(self.snapshot.read_bytes()).hexdigest()
        self.manifest["classes"]["Illuminate\\T"] = {"hack": "src/Illuminate/T.hack", "php": "src/Illuminate/T.php"}
        (self.root / "laravel-parity.json").write_text(json.dumps(self.manifest))
        (self.root / "src/Illuminate/T.hack").write_text(
            "namespace Illuminate; trait T { public function shared(): void {} public function guarded(): void {}"
            " public function extra(): void {} }")
        self.source.write_text("namespace Illuminate; final class A { use T; "
                               "public function present(bool $flag = true): string { return ''; } }")
        summary = json.loads(self.run_audit("--report").stdout)["summary"]
        # T declares A's upstream shared(); a changed visibility (guarded) or
        # a method no upstream class has (extra) stays visible.
        self.assertEqual(summary["signature_findings_explained_by_rule"], {"upstream_method_declared_above": 1})
        self.assertEqual(summary["signature_findings_unresolved"], {"unexpected_method": 3, "visibility": 1})

    def test_a_dropped_null_return_is_explained_only_when_the_hack_method_throws(self):
        self.use_php("namespace Illuminate; class A { public function present(bool $flag = true): ?string {} "
                     "public function missing(): void {} }")
        self.source.write_text("namespace Illuminate; final class A { public function present(bool $flag = true): string "
                               "{ if ($flag) { return 'ok'; } throw new \\Exception('none'); } }")
        summary = json.loads(self.run_audit("--report").stdout)["summary"]
        self.assertEqual(summary["signature_findings_explained_by_rule"], {"return_error_member_thrown": 1})
        self.source.write_text("namespace Illuminate; final class A { public function present(bool $flag = true): string "
                               "{ return ''; } public function other(): void { throw new \\Exception('x'); } }")
        summary = json.loads(self.run_audit("--report").stdout)["summary"]
        self.assertEqual(summary["signature_findings_explained_by_rule"], {})
        self.assertEqual(summary["signature_findings_unresolved"], {"return_type": 1, "unexpected_method": 1})

    def test_class_filter_preserves_source_provenance(self):
        upstream = json.loads(self.run_audit("--check", "--report", "--class", r"Illuminate\A").stdout)
        mapped, = upstream["mapped"]
        self.assertEqual(mapped["class"], r"Illuminate\A")
        self.assertEqual(mapped["hack_class"], r"Illuminate\A")
        self.assertEqual(mapped["hack"], "src/Illuminate/A.hack")
        self.assertTrue(mapped["php"].endswith("/src/Illuminate/A.php"))

    def test_extension_references_stay_visible_in_ported_signatures(self):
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
        self.source.write_text(r"""namespace Illuminate;
            final class A {
                public function reference(\Illuminate\A $value): \Illuminate\A {}
                public function extension(): \Hacklar\LocalExtension {}
            }""")
        report = json.loads(self.run_audit("--report").stdout)
        mapped, = report["mapped"]
        self.assertEqual(mapped["extension_dependencies"], [r"\Hacklar\LocalExtension"])
        self.assertEqual(len(mapped["findings"]), 1)
        self.assertEqual(mapped["findings"][0]["id"], r"return_type:Illuminate\A::extension")
        self.assertEqual(mapped["signatures"]["extension"]["hack"]["origin"], r"Illuminate\A")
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
        self.source.write_text("namespace Illuminate; final class A { public function present(): string {} }")
        report = json.loads(self.run_audit("--report").stdout)
        kinds = {x["kind"] for x in report["mapped"][0]["findings"]}
        self.assertIn("parameter_count", kinds)
        self.assertNotIn("parameter_by_reference", kinds)

    def test_new_missing_method_is_a_regression(self):
        self.source.write_text("namespace Illuminate; final class A {}")
        run = self.run_audit("--check")
        self.assertEqual(run.returncode, 1)
        self.assertIn("missing_method:Illuminate\\A::present", run.stdout)

    def test_resolved_debt_must_be_removed_from_the_baseline(self):
        self.source.write_text(self.source.read_text().replace("return 'ok';", "return 'ok';")[:-1] + " public function missing(): void {} }")
        run = self.run_audit("--check")
        self.assertEqual(run.returncode, 1)
        self.assertIn("Resolved; refresh the baseline", run.stdout)
        self.assertIn("Recorded omission is no longer missing: Illuminate\\A::missing", run.stdout)
        self.omissions.write_text("")
        self.assertEqual(self.run_audit("--write-baseline").returncode, 0)
        self.assertEqual(self.run_audit("--check", "--strict").returncode, 0)

    def test_extra_core_declaration_cannot_hide_in_a_mapped_file(self):
        self.source.write_text(self.source.read_text() + " final class Hidden {}")
        run = self.run_audit("--write-baseline")
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("unmapped core declaration Illuminate\\Hidden", run.stderr)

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
        self.source.write_text("namespace Illuminate; enum A: string { Removed = 'removed'; Changed = 'expected'; }")
        self.omissions.write_text("Illuminate\\A::description\tleft out on purpose\n")
        self.assertEqual(self.run_audit("--write-baseline").returncode, 0)
        self.assertEqual(self.run_audit("--check").returncode, 0)

        self.source.write_text("namespace Illuminate; enum A: int { Changed = 1; Added = 2; }")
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
