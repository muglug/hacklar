"""Notation equivalences of the parity type comparator: pairs that only spell the same
type differently match, and narrowings or replacements stay findings."""
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "bin"))
from parity_compare import Context, parse_type, qualify_relative, relative_name, types_match
from parity_source import parse


def method(origin="Illuminate\\Database\\Connection", generics=(), class_generics=()):
    return {"origin": origin, "generics": [list(g) for g in generics],
            "class_generics": [list(g) for g in class_generics]}


COLLECTION_PHP = method("Illuminate\\Support\\Collection", class_generics=[("TKey", "array-key"), ("TValue", None)])
COLLECTION_HACK = method("Illuminate\\Support\\Collection", class_generics=[("Tk", "arraykey"), ("Tv", None)])


def same(php, hack, parameter=True, php_method=None, hack_method=None, **options):
    context = Context("Illuminate\\Database\\Connection", php_method or method(), hack_method or method(), **options)
    context.parameter = parameter
    return types_match(php, hack, context)


class RelativeNameTest(unittest.TestCase):
    def test_qualified_relative_names_take_the_declaring_namespace(self):
        self.assertEqual(relative_name("Query\\Grammars\\Grammar", "Illuminate\\Database"),
                         "Illuminate\\Database\\Query\\Grammars\\Grammar")
        self.assertEqual(relative_name("Types\\Type", "Illuminate\\JsonSchema"), "Illuminate\\JsonSchema\\Types\\Type")

    def test_rooted_global_and_imported_names_are_kept(self):
        for name in ["\\HackCompat\\Console\\SignalHandler", "HH\\Lib\\Ref", "Illuminate\\Support\\Collection",
                     "Grammar", "Tk"]:
            self.assertEqual(relative_name(name, "Illuminate\\Database"), name)
        self.assertEqual(relative_name("Query\\Grammar", ""), "Query\\Grammar")

    def test_tree_walk_reaches_unions_arguments_and_shapes(self):
        job = ("name", "Illuminate\\Queue\\Jobs\\Job", ())
        node = qualify_relative(parse_type("?Awaitable<Collection<int, Jobs\\Job>>"), "Illuminate\\Queue\\RedisQueue")
        self.assertEqual(node, parse_type("?Awaitable<Collection<int, Illuminate\\Queue\\Jobs\\Job>>"))
        node = qualify_relative(parse_type("shape('a' => Jobs\\Job)"), "Illuminate\\Queue\\RedisQueue")
        self.assertEqual(node, ("shape", (("a", False, job),), False))

    def test_hack_imports_are_rooted_when_parsed(self):
        source = """namespace Illuminate\\Console;
use type HackCompat\\Console\\SignalHandler;
class Signals { public function register(SignalHandler $h, Sub\\Thing $t): void {} }"""
        params = parse(source, "Signals.hack")["Illuminate\\Console\\Signals"]["methods"]["register"]["parameters"]
        self.assertEqual([p["type"] for p in params], ["\\HackCompat\\Console\\SignalHandler", "Sub\\Thing"])


class EquivalenceTest(unittest.TestCase):
    def assertEquivalent(self, php, hack, **options):
        self.assertTrue(same(php, hack, **options), f"{php} and {hack} should be equivalent")

    def assertDistinct(self, php, hack, **options):
        self.assertFalse(same(php, hack, **options), f"{php} and {hack} should stay a finding")

    def test_relative_and_full_class_names(self):
        self.assertEquivalent("Illuminate\\Database\\Query\\Grammars\\Grammar", "Query\\Grammars\\Grammar")
        self.assertEquivalent("\\Illuminate\\Database\\Query\\Grammars\\Grammar", "Query\\Grammars\\Grammar")
        self.assertEquivalent("Query\\Grammars\\Grammar", "\\Illuminate\\Database\\Query\\Grammars\\Grammar")
        self.assertEquivalent("Illuminate\\Support\\Collection<int, Illuminate\\Database\\Query\\Expression>",
                              "Awaitable<Illuminate\\Support\\Collection<int,Query\\Expression>>", parameter=False)
        # The relative name resolves to a different class: a real replacement.
        self.assertDistinct("Illuminate\\Contracts\\Queue\\Job", "Jobs\\Job",
                            hack_method=method("Illuminate\\Queue\\Worker"))
        self.assertDistinct("Illuminate\\Database\\Query\\Grammars\\Grammar", "Schema\\Grammars\\Grammar")
        # A rooted Hack name is global, never relative.
        self.assertDistinct("Illuminate\\Database\\Query\\Grammars\\Grammar", "\\Query\\Grammars\\Grammar")
        # An imported vendor name never becomes a framework class.
        self.assertDistinct("Symfony\\Component\\Console\\Command\\Command", "Illuminate\\Console\\Command",
                            php_method=method("Illuminate\\Console\\Application"),
                            hack_method=method("Illuminate\\Console\\Application"))

    def test_generic_names_by_position(self):
        options = {"php_method": COLLECTION_PHP, "hack_method": COLLECTION_HACK}
        self.assertEquivalent("array<TKey, TValue>", "dict<Tk, Tv>", **options)
        self.assertEquivalent("iterable<TKey, TValue>", "KeyedTraversable<Tk, Tv>", **options)
        self.assertDistinct("TKey", "Tv", **options)
        self.assertDistinct("TValue", "mixed", parameter=False, **options)
        self.assertDistinct("mixed", "Tv", **options)

    def test_static_and_this(self):
        self.assertEquivalent("static", "this", parameter=False)
        self.assertEquivalent("$this", "this", parameter=False)
        self.assertEquivalent("self", "this", parameter=False)
        self.assertEquivalent("static", "Illuminate\\Database\\Connection", parameter=False, hack_final=True)
        self.assertDistinct("static", "Illuminate\\Database\\Connection", parameter=False)
        self.assertDistinct("$this|TWhenReturnType", "this", parameter=False,
                            php_method=method(generics=[("TWhenReturnType", None)]))

    def test_scalars_unions_and_nullability(self):
        self.assertEquivalent("array-key", "arraykey")
        self.assertEquivalent("int|string", "arraykey")
        self.assertEquivalent("int|float", "num")
        self.assertEquivalent("?string", "string|null")
        self.assertEquivalent("string|null", "?string")
        self.assertDistinct("string|null", "string")
        self.assertDistinct("int|string", "int")
        self.assertDistinct("UnitEnum|string", "string")
        self.assertDistinct("int|float", "float")
        self.assertDistinct("mixed", "string")
        self.assertDistinct("mixed", "nonnull")
        self.assertDistinct("object", "nonnull", parameter=False)

    def test_callables(self):
        self.assertEquivalent("callable(int): string", "(function(int): string)")
        self.assertEquivalent("\\Closure", "(function(): void)")
        self.assertEquivalent("(callable(TValue): bool)|null", "?(function(int): bool)")
        # A callable string alternative is dropped.
        self.assertDistinct("callable|string", "(function(): void)")
        self.assertDistinct("(callable(): mixed)|null", "(function(): mixed)")

    def test_arrays(self):
        self.assertEquivalent("array<string, int>", "dict<string, int>")
        self.assertEquivalent("list<string>", "vec<string>")
        self.assertEquivalent("array<int, string>", "vec<string>")
        self.assertDistinct("array<string, int>", "vec<int>")
        self.assertDistinct("array<int, int|string>", "vec<string>")
        self.assertDistinct("array|string", "vec<string>")

    def test_spacing_and_leading_backslashes(self):
        self.assertEquivalent("\\Illuminate\\Support\\Collection<int,  string>",
                              "Illuminate\\Support\\Collection<int,string,>")
        self.assertEquivalent("array< string , int >", "dict<string,int>")

    def test_unknown_constant_sets_and_conditionals_stay_findings(self):
        self.assertDistinct("'v'|'vv'|Symfony\\Output::VERBOSITY_*|null", "?arraykey")
        self.assertDistinct("($key is null ? array : mixed)", "mixed", parameter=False)


if __name__ == "__main__":
    unittest.main()
