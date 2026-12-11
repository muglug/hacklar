"""Notation equivalences of the parity type comparator: pairs that only spell the same
type differently match, and narrowings or replacements stay findings."""
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "bin"))
from parity_compare import (Context, by_reference_returned, conditional_branches, forwarded_call_as_static,
                            parse_type, qualify_relative, relative_name, trailing_optional_parameters,
                            type_rule, types_match)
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


def rule(php, hack, parameter=True, throws=False, subclass=None, null_default=False):
    context = Context("Illuminate\\Database\\Connection", method(), method())
    context.parameter = parameter
    context.subclass = subclass
    return type_rule(php, hack, context, throws, null_default)


def hierarchy(hack_name, php_name, context):
    """A Hack class Illuminate\\Container\\Container implementing the contract, and an enum."""
    if hack_name.endswith("Status"):
        return False
    return hack_name.endswith("Container\\Container") and php_name in {
        "object", "Illuminate\\Contracts\\Container\\Container"}


class NarrowingTest(unittest.TestCase):
    """A Hack type that is a strict subset of the PHP type is explained, labelled by
    side; a wider or incompatible Hack type stays unresolved."""

    def test_mixed_against_any_hack_type(self):
        self.assertEqual(rule("mixed", "int"), "parameter_narrowed_from_mixed")
        self.assertEqual(rule("mixed", "vec<string>"), "parameter_narrowed_from_mixed")
        self.assertEqual(rule("mixed|null", "Illuminate\\Support\\Collection<int, string>"),
                         "parameter_narrowed_from_mixed")
        self.assertEqual(rule("mixed", "Awaitable<string>", parameter=False), "return_narrowed_from_mixed")

    def test_union_subsets(self):
        self.assertEqual(rule("string|array", "string"), "parameter_narrowed")
        self.assertEqual(rule("string|int", "int", parameter=False), "return_narrowed")
        self.assertEqual(rule("string|null", "string"), "parameter_narrowed")
        self.assertEqual(rule("$this|TWhenReturnType", "this", parameter=False), "return_narrowed")

    def test_dropped_callable_and_class_string_alternatives(self):
        self.assertEqual(rule("Closure|string", "(function(): void)"), "parameter_narrowed")
        self.assertEqual(rule("callable|class-string", "(function(int): bool)"), "parameter_narrowed")
        self.assertEqual(rule("Closure|class-string<Illuminate\\A>", "classname<Illuminate\\A>"), "parameter_narrowed")

    def test_elements_and_containers(self):
        self.assertEqual(rule("array<int, int|string>", "vec<string>"), "parameter_narrowed")
        self.assertEqual(rule("list<mixed>", "vec<int>", parameter=False), "return_narrowed")
        self.assertEqual(rule("iterable", "(int, int)"), "parameter_narrowed")
        self.assertEqual(rule("iterable<int, string>", "vec<string>"), "parameter_narrowed")
        self.assertEqual(rule("string", "classname<Illuminate\\A>"), "parameter_narrowed")
        self.assertEqual(rule("array<string>", "vec<nothing>", parameter=False), "return_narrowed")

    def test_hack_subclasses_of_the_php_class(self):
        self.assertEqual(rule("Illuminate\\Contracts\\Container\\Container", "Illuminate\\Container\\Container",
                              subclass=hierarchy), "parameter_narrowed")
        self.assertEqual(rule("object", "Illuminate\\Container\\Container", subclass=hierarchy), "parameter_narrowed")
        self.assertIsNone(rule("object", "Illuminate\\Status", subclass=hierarchy))
        self.assertIsNone(rule("Illuminate\\Contracts\\Container\\Container", "Illuminate\\Container\\Container"))
        self.assertIsNone(rule("Illuminate\\Contracts\\Container\\Container", "Illuminate\\Http\\Request",
                               subclass=hierarchy))

    def test_noreturn_for_a_method_that_always_throws(self):
        self.assertEqual(rule("void", "noreturn", parameter=False), "return_narrowed")
        self.assertEqual(rule("string|null", "noreturn", parameter=False), "return_narrowed")
        self.assertIsNone(rule("noreturn", "void", parameter=False))

    def test_enum_names_for_class_strings(self):
        self.assertEqual(rule("class-string<Illuminate\\Status>", "enum<Illuminate\\Status>"), "parameter_narrowed")
        self.assertEqual(rule("class-string", "HH\\enumname<Illuminate\\Status>"), "parameter_narrowed")
        self.assertEqual(rule("string", "enum<Illuminate\\Status>"), "parameter_narrowed")
        self.assertIsNone(rule("class-string<Illuminate\\Status>", "enum<Illuminate\\Other>"))
        self.assertIsNone(rule("int", "enum<Illuminate\\Status>"))

    def test_native_date_time_classes_implement_the_interface(self):
        self.assertEqual(rule("DateTimeInterface|DateInterval|int",
                              "int|\\DateInterval|\\DateTime|\\DateTimeImmutable"), "parameter_narrowed")
        self.assertEqual(rule("DateTimeInterface", "DateTimeImmutable", parameter=False), "return_narrowed")
        self.assertIsNone(rule("DateTimeImmutable", "DateTimeInterface"))
        self.assertIsNone(rule("DateTime", "DateTimeImmutable"))
        self.assertIsNone(rule("DateTimeInterface|int", "DateInterval"))

    def test_error_members_need_a_throw(self):
        self.assertEqual(rule("string|null", "string", parameter=False, throws=True), "return_error_member_thrown")
        self.assertEqual(rule("string|false", "string", parameter=False, throws=True), "return_error_member_thrown")
        self.assertEqual(rule("Redis|int|false", "Awaitable<int>", parameter=False, throws=True),
                         "return_error_member_thrown")
        self.assertIsNone(rule("string|null", "string", parameter=False))
        self.assertIsNone(rule("?string", "string", parameter=False))
        self.assertIsNone(rule("int|false", "Awaitable<int>", parameter=False))
        self.assertEqual(rule("string|bool", "string", parameter=False), "return_narrowed")

    def test_conditional_return_types(self):
        self.assertEqual(conditional_branches("($key is null ? array<string> : ($key is int ? int : string|null))"),
                         ["array<string>", "int", "string|null"])
        self.assertIsNone(conditional_branches("(Closure(int): string)|null"))
        conditional = "($key is null ? array<array|string|int|bool|null> : array|string|int|bool|null)"
        self.assertEqual(rule(conditional, "?string", parameter=False), "return_conditional_branch")
        self.assertEqual(rule(conditional, "vec<string>", parameter=False), "return_conditional_branch")
        self.assertEqual(rule("($count is 1 ? TValue|null : static)", "this", parameter=False),
                         "return_conditional_branch")
        self.assertIsNone(rule(conditional, "float", parameter=False))
        self.assertIsNone(rule(conditional, "?string"))

    def test_null_defaults_admit_null(self):
        self.assertEqual(rule("string", "?string", null_default=True), "parameter_null_default")
        self.assertEqual(rule("string|array", "?string", null_default=True), "parameter_null_default")
        self.assertEqual(rule("string|array", "string", null_default=True), "parameter_narrowed")
        self.assertIsNone(rule("string", "?int", null_default=True))
        self.assertIsNone(rule("string", "?string", parameter=False, null_default=True))
        self.assertIsNone(rule("string", "?string"))

    def test_wider_or_incompatible_types_stay_unresolved(self):
        for php, hack in [("string", "arraykey"), ("string", "?string"), ("int", "?int"), ("int", "mixed"),
                          ("DateTimeInterface|DateInterval|int", "mixed"), ("string|int", "float"),
                          ("string", "Hacklar\\Sql"), ("array", "string"), ("callable", "string"),
                          ("Illuminate\\Support\\Collection<int, mixed>", "Illuminate\\Support\\Collection<int, string>"),
                          ("iterable<string>", "vec<int>"), ("list<string>", "dict<string, string>")]:
            self.assertIsNone(rule(php, hack), (php, hack))
            self.assertIsNone(rule(php, hack, parameter=False), (php, hack))
        self.assertIsNone(rule("static", "Illuminate\\Support\\Collection<Tk, Tv>", parameter=False))
        self.assertIsNone(rule("void", "string", parameter=False))


def signature(*parameters, static=False, returns="void", forwarded=None):
    return {"static": static, "variadic": any(p.get("variadic") for p in parameters), "return_type": returns,
            "forwarded_from": forwarded,
            "parameters": [{"name": "x", "optional": False, "variadic": False, "by_reference": False, **p}
                           for p in parameters]}


class NonTypeRuleTest(unittest.TestCase):
    def test_by_reference_results_are_returned(self):
        php = signature({"name": "stub", "by_reference": True}, {"name": "name"})
        self.assertTrue(by_reference_returned(php, signature({"name": "stub"}, {"name": "name"}, returns="string")))
        self.assertFalse(by_reference_returned(php, signature({"name": "stub"}, {"name": "name"})))
        self.assertFalse(by_reference_returned(php, signature({"name": "stub"}, {"name": "name"},
                                                               returns="Awaitable<void>")))
        inout = signature({"name": "stub"}, {"name": "name", "by_reference": True}, returns="string")
        self.assertFalse(by_reference_returned(signature({"name": "stub"}, {"name": "name"}), inout))

    def test_trailing_optional_parameters(self):
        php = signature({"name": "key"})
        self.assertTrue(trailing_optional_parameters(php, signature({"name": "key"}, {"name": "connection", "optional": True})))
        self.assertFalse(trailing_optional_parameters(php, signature({"name": "key"}, {"name": "connection"})))
        self.assertFalse(trailing_optional_parameters(php, signature({"name": "connection", "optional": True},
                                                                     {"name": "key"})))
        self.assertFalse(trailing_optional_parameters(php, signature({"name": "key"},
                                                                     {"name": "rest", "optional": True, "variadic": True})))
        self.assertFalse(trailing_optional_parameters(signature({"name": "key"}, {"name": "value"}),
                                                      signature({"name": "key"})))

    def test_forwarded_calls_become_generated_statics(self):
        magic = {"__call": {}, "__callStatic": {}}
        php = signature(forwarded="Illuminate\\Database\\Eloquent\\Builder")
        self.assertTrue(forwarded_call_as_static(php, signature(static=True), magic))
        self.assertFalse(forwarded_call_as_static(php, signature(static=True), {"__call": {}}))
        self.assertFalse(forwarded_call_as_static(signature(), signature(static=True), magic))
        self.assertFalse(forwarded_call_as_static(signature(static=True, forwarded="X"), signature(), magic))


if __name__ == "__main__":
    unittest.main()
