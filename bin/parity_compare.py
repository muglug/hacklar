"""Structural findings are review work, not a claim of behavioral compatibility."""
import hashlib
import json
import re

from parity_source import tokenize, compact


NATIVE_PHP = {"ArrayAccess", "Closure", "Countable", "DateTime", "DateTimeImmutable",
              "Exception", "Iterator", "IteratorAggregate", "JsonSerializable",
              "RuntimeException", "Serializable", "SessionHandlerInterface", "Stringable",
              "Throwable", "Traversable"}


# ---------------------------------------------------------------------------
# Type comparison
#
# PHP types (native or PHPDoc) and Hack types are parsed into small trees and
# compared with the rules below. Each rule is a translation where the Hack type
# accepts exactly, or more precisely, what the PHP type documents, without
# changing what a caller can pass or receive. Anything the rules do not cover
# stays a finding: a narrower or wider parameter, a nullable return, a
# replacement class, a dropped union member, `string` for `int|string`, ...
#
# SOUND TRANSLATIONS (the audit table; each entry names the code enforcing it)
#
#  PHP                                Hack                         Why
#  ---------------------------------  ---------------------------  -------------------------------------------
#  integer, boolean, double, real     int, bool, float             PHPDoc spellings of the same scalars
#                                                                  (PHP_ALIASES)
#  true, false, literal 'a', 1, 1.5   bool, string, int, float     Hack has no literal types; the base type is
#                                                                  the only spelling (canon)
#  non-empty-string, numeric-string,  string, int                  PHPStan refinements Hack cannot express
#  positive-int, int<0, max>, ...                                  (PHP_REFINEMENTS)
#  array-key, int|string              arraykey                     the same set (UNION_ALIASES)
#  int|float                          num                          the same set (UNION_ALIASES)
#  ?T, T|null                         ?T, T|null                   the same set (union parsing)
#  mixed, mixed|null                  mixed, ?nonnull              the same set; mixed already holds null
#  mixed (return only)                nonnull                      a caller still receives a mixed value
#  never, no-return                   noreturn                     the same bottom type (PHP_ALIASES)
#  static, $this                      this                         late static binding (match_leaf)
#  self, or the declaring class name  this, or the declaring class this is at least as precise as self
#  static, $this                      the class compared, when     a final Hack class has no subclass for
#                                     its Hack declaration is      `static` to name (hack_final)
#                                     final
#  static, $this on a method a        the forwarding target class  __call/__callStatic answer with a fresh
#  FORWARDED_STATIC class forwards                                 target instance (FORWARDED_STATIC)
#  callable, Closure, Closure(A): R,  (function(A): R)             Hack function types are Hack's callables;
#  callable(A): R                                                  signatures are not compared (CALLABLES)
#  class-string, class-string<T>      classname<T>, class<T>       Hack's spellings (PHP_ALIASES, HACK_ALIASES)
#  array (no element type)            vec, dict, keyset, shape,    any Hack array, or the read-only array
#                                     tuple, Container,            interfaces (HACK_ARRAYS)
#                                     KeyedContainer
#  V[], array<V>                      vec<V>, keyset<V>, dict<_,V>, element types compared (match_array)
#                                     Container<V>, KeyedContainer<_,V>
#  array<K, V>                        dict<K,V>, KeyedContainer<K,V>, vec<V> when K is int,
#                                     keyset<V> when K and V are the element type
#  list<V>, non-empty-list<V>         vec<V>
#  array{a: T, b?: U}                 shape('a' => T, ?'b' => U)   same keys, optionality and value types
#  array{T, U}                        (T, U)                       a positional shape is a tuple
#  iterable, Traversable              Traversable<_>,              Hack's Traversable also admits arrays,
#                                     KeyedTraversable<_,_>        like PHP's iterable (match_array)
#  iterable<V>, iterable<K, V>        Traversable<V>, KeyedTraversable<K,V>
#  Foo (no generic arguments)         Foo<A, B>                    PHP leaves the arguments unchecked
#  Foo<*>                             Foo<anything>                PHPStan's "any argument"
#  Foo relative to the namespace      Ns\Foo                       the same class (same_class)
#  Ns\Sub\Foo                         Sub\Foo written in Ns         a Hack qualified name without a leading
#                                                                  backslash is namespace-relative; imports
#                                                                  are rooted when parsed (qualify_relative)
#  T (method @template)               T2 (method generic)          consistent renaming within the method
#  T (class @template, position i)    T2 (class generic, pos. i)   the same class parameter; when the lists
#                                                                  differ in length, one renaming per pair of
#                                                                  declaring classes must hold across all
#                                                                  methods of the class
#  mixed                              T, an unbounded method       the caller chooses T, so any value
#                                     generic                      still fits
#  T, an unbounded method @template,  mixed (parameter only)       a parameter of mixed accepts any T, so a
#  or a union holding one                                          union with T in it is mixed too
#  T                                  a transparent Hack alias     `type X = T` and `case type X = A | B` name
#                                     (`type`, `case type`) of T   the same type; `newtype` stays opaque
#                                                                  (hack_expander)
#  T (return)                         Awaitable<T>                 an async method returns its value through
#                                                                  an awaitable (types_match)
#
# A PHPDoc type refines the native one, so it is the one compared when present.
# PHPStan's static<A, B> must also match the class's own type parameters.
# ---------------------------------------------------------------------------

PHP_ALIASES = {
    "integer": "int", "boolean": "bool", "double": "float", "real": "float",
    "true": "bool", "false": "bool", "$this": "this", "static": "this",
    "array-key": "arraykey", "never": "noreturn", "never-return": "noreturn",
    "never-returns": "noreturn", "no-return": "noreturn", "class-string": "classname",
    "non-empty-array": "array", "non-empty-list": "list",
}
HACK_ALIASES = {"class": "classname"}
# PHPStan refinements of a scalar that Hack has no way to spell.
PHP_REFINEMENTS = {
    **{name: "string" for name in [
        "non-empty-string", "non-falsy-string", "truthy-string", "numeric-string",
        "lowercase-string", "uppercase-string", "non-empty-lowercase-string",
        "non-empty-uppercase-string", "literal-string", "non-empty-literal-string"]},
    **{name: "int" for name in [
        "positive-int", "negative-int", "non-negative-int", "non-positive-int", "non-zero-int"]},
}
# Unions that Hack spells with one name.
UNION_ALIASES = {"arraykey": ("int", "string"), "num": ("float", "int")}
BUILTINS = {"int", "string", "float", "bool", "null", "void", "mixed", "nonnull", "noreturn", "array",
            "list", "iterable", "classname", "this", "self", "resource", "object", "nothing", "dynamic"}
HH_AUTOIMPORTS = {"Traversable", "KeyedTraversable", "Container", "KeyedContainer", "Iterator", "KeyedIterator",
                  "Iterable", "KeyedIterable", "Awaitable", "AsyncIterator", "AsyncKeyedIterator", "AsyncGenerator",
                  "Generator", "Stringish", "StringishObject", "Vector", "Map", "Set", "ImmVector", "ImmMap",
                  "ImmSet", "Pair", "IDisposable", "IAsyncDisposable", "XHPChild", "AnyArray"}
CALLABLES = {"callable", "closure", "pure-callable", "pure-closure"}
HACK_ARRAYS = {"vec", "dict", "keyset", "varray", "darray", "varray_or_darray", "vec_or_dict",
               "anyarray", "container", "keyedcontainer"}
HACK_TRAVERSABLES = {"traversable", "keyedtraversable"}
# PHP __call/__callStatic forwarding that answers with a new target instance, so a forwarded
# `static`/`$this` is that target: Model::where() returns an Eloquent builder, and
# Schedule::daily() a PendingEventAttributes. Other forwarding returns the caller itself.
FORWARDED_STATIC = {
    "Illuminate\\Database\\Eloquent\\Model": "Illuminate\\Database\\Eloquent\\Builder",
    "Illuminate\\Console\\Scheduling\\Schedule": "Illuminate\\Console\\Scheduling\\PendingEventAttributes",
}

TYPE_TOKEN = re.compile(r"""\s*(?:(?P<string>'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*")|(?P<number>-?\d+(?:\.\d+)?)|"""
                        r"""(?P<word>\$?[A-Za-z_\\][A-Za-z_0-9\\-]*)|(?P<symbol>::|=>|\.\.\.|\S))""")


class TypeSyntax(Exception):
    pass


def display_type(value):
    """A finding's type text: whitespace collapsed, leading namespace separators dropped."""
    value = " ".join((value or "").split())
    return re.sub(r"(?<![\w\\])\\(?=[A-Za-z_])", "", value)


def union(members):
    flat = []
    for member in members:
        flat.extend(member[1] if member[0] == "union" else [member])
    if ("name", "mixed", ()) in flat:
        return ("name", "mixed", ())
    if ("name", "nonnull", ()) in flat and ("name", "null", ()) in flat:
        return ("name", "mixed", ())
    unique = tuple(sorted(set(flat), key=repr))
    return unique[0] if len(unique) == 1 else ("union", unique)


class TypeParser:
    def __init__(self, text):
        self.tokens = [(m.lastgroup, m.group(m.lastgroup)) for m in TYPE_TOKEN.finditer(text)]
        self.index = 0

    def peek(self, offset=0):
        index = self.index + offset
        return self.tokens[index] if index < len(self.tokens) else (None, None)

    def take(self, expected=None):
        kind, text = self.peek()
        if kind is None or (expected is not None and text != expected):
            raise TypeSyntax(expected)
        self.index += 1
        return text

    def skip_group(self):
        """Skip a bracketed group starting at the current opening token."""
        depth = 0
        while True:
            text = self.take()
            if text in "<({[":
                depth += 1
            elif text in ">)}]":
                depth -= 1
                if depth == 0:
                    return

    def parse(self):
        node = self.union()
        if self.peek()[0] is not None:
            raise TypeSyntax("trailing tokens")
        return node

    def union(self):
        members = [self.intersection()]
        while self.peek()[1] == "|":
            self.take()
            members.append(self.intersection())
        return union(members)

    def intersection(self):
        node = self.postfix()
        if self.peek()[1] == "&" and self.peek(1)[1] not in {"...", None} and not str(self.peek(1)[1]).startswith("$"):
            raise TypeSyntax("intersection")
        return node

    def postfix(self):
        node = self.prefix()
        while self.peek()[1] == "[" and self.peek(1)[1] == "]":
            self.take()
            self.take()
            node = ("name", "array", (node,))
        return node

    def prefix(self):
        kind, text = self.peek()
        if text == "?":
            self.take()
            return union([("name", "null", ()), self.prefix()])
        if text == "(":
            if self.peek(1)[1] == "function":
                self.skip_group()
                return ("callable",)
            self.take()
            items, trailing = [], False
            while self.peek()[1] != ")":
                if self.peek()[0] == "word" and self.peek()[1].startswith("$"):
                    raise TypeSyntax("conditional type")
                items.append(self.union())
                if self.peek()[1] == ",":
                    self.take()
                    trailing = True
                else:
                    trailing = False
            self.take(")")
            if len(items) == 1 and not trailing:
                return items[0]
            return ("tuple", tuple(items))
        if kind == "string":
            self.take()
            return ("name", "string", ())
        if kind == "number":
            self.take()
            return ("name", "float" if "." in text else "int", ())
        if kind != "word":
            raise TypeSyntax(text)
        self.take()
        if text in {"covariant", "contravariant"} and self.peek()[0] == "word":
            return self.prefix()
        if self.peek()[1] == "::":
            raise TypeSyntax("class constant")
        if text == "shape" and self.peek()[1] == "(":
            return self.hack_shape()
        if self.peek()[1] == "{":
            return self.php_shape(text)
        if self.peek()[1] == "(" and text.lstrip("\\").lower() in CALLABLES | {"function"}:
            self.skip_group()
            if self.peek()[1] == ":":
                self.take()
                self.postfix()
            return ("callable",)
        args = ()
        if self.peek()[1] == "<":
            self.take()
            items = []
            while self.peek()[1] != ">":
                if self.peek()[1] == "*":
                    self.take()
                    items.append(("any",))
                else:
                    items.append(self.union())
                if self.peek()[1] == ",":
                    self.take()
            self.take(">")
            args = tuple(items)
        return ("name", text, args)

    def hack_shape(self):
        self.take("(")
        fields, open_shape = [], False
        while self.peek()[1] != ")":
            if self.peek()[1] == "...":
                self.take()
                open_shape = True
            else:
                optional = self.peek()[1] == "?"
                if optional:
                    self.take()
                key = self.take()
                if key.startswith(("'", '"')):
                    key = key[1:-1]
                self.take("=>")
                fields.append((key, optional, self.union()))
            if self.peek()[1] == ",":
                self.take()
        self.take(")")
        return ("shape", tuple(sorted(fields, key=repr)), open_shape)

    def php_shape(self, name):
        if name.lstrip("\\").lower() not in {"array", "list", "non-empty-array", "non-empty-list"}:
            raise TypeSyntax("object shape")
        self.take("{")
        fields, open_shape, position = [], False, 0
        while self.peek()[1] != "}":
            if self.peek()[1] == "...":
                self.take()
                open_shape = True
            elif self.peek(1)[1] in {":", "?"} and self.peek()[0] in {"word", "string", "number"}:
                key = self.take()
                key = key[1:-1] if key.startswith(("'", '"')) else key
                optional = self.peek()[1] == "?"
                if optional:
                    self.take()
                self.take(":")
                fields.append((key, optional, self.union()))
            else:
                fields.append((str(position), False, self.union()))
                position += 1
            if self.peek()[1] == ",":
                self.take()
        self.take("}")
        if position and position == len(fields) and not open_shape:
            return ("tuple", tuple(node for _, _, node in fields))
        return ("shape", tuple(sorted(fields, key=repr)), open_shape)


def parse_type(value):
    """A type tree, or ("opaque", text) when the syntax is outside the comparator."""
    try:
        return TypeParser(value).parse()
    except TypeSyntax:
        return ("opaque", display_type(value))


def canon(node, php, expand=None):
    """Apply the spelling rules of the table to one side's tree. expand(name, args)
    may replace a Hack alias with the type it names."""
    kind = node[0]
    if kind == "union":
        return union(canon(member, php, expand) for member in node[1])
    if kind == "tuple":
        return ("tuple", tuple(canon(item, php, expand) for item in node[1]))
    if kind == "shape":
        return ("shape", tuple((k, o, canon(v, php, expand)) for k, o, v in node[1]), node[2])
    if kind != "name":
        return node
    name, args = node[1], tuple(canon(arg, php, expand) for arg in node[2])
    bare = name.lstrip("\\")
    if not php and bare.startswith("HH\\") and bare.count("\\") == 1:
        bare = bare[3:]
    if expand is not None:
        expanded = expand(bare, node[2])
        if expanded is not None:
            return canon(expanded, php, expand)
    lower = bare.lower()
    if php:
        lower = PHP_REFINEMENTS.get(lower, lower)
        lower = PHP_ALIASES.get(lower, lower)
        if lower == "int":
            args = ()
        if lower in {"this", "self"} or lower in PHP_ALIASES.values() or lower in PHP_REFINEMENTS.values():
            bare = lower
    else:
        lower = HACK_ALIASES.get(lower, lower)
    if lower in CALLABLES:
        return ("callable",)
    if lower in UNION_ALIASES:
        return union([("name", member, ()) for member in UNION_ALIASES[lower]])
    if lower in BUILTINS or (not php and lower in HACK_ARRAYS | HACK_TRAVERSABLES):
        bare = lower
    return ("name", bare, args)


class Context:
    """What a type name means inside one method on each side."""

    def __init__(self, name, php_method, hack_method, static_target=None, hack_final=False, class_renaming=None,
                 hack_aliases=None):
        self.name = name
        self.hack_aliases = hack_aliases or {}
        self.class_renaming = {} if class_renaming is None else class_renaming
        self.static_target = static_target
        self.hack_final = hack_final
        self.php_origin = php_method.get("origin", "")
        self.hack_origin = hack_method.get("origin", "")
        self.forwarded = php_method.get("forwarded_from")
        self.php_generics = {g: b for g, b in php_method.get("generics", [])}
        self.hack_generics = {g: b for g, b in hack_method.get("generics", [])}
        self.php_class_generics = [g for g, _ in php_method.get("class_generics", [])]
        self.hack_class_generics = [g for g, _ in hack_method.get("class_generics", [])]
        self.renaming = {}
        self.parameter = True
        # Narrowing mode (narrows): accept a Hack type that is a subset of the PHP one.
        self.narrow = False
        # subclass(hack_name, php_name): whether the Hack class extends or implements
        # the PHP class or interface of that name (narrowing mode only).
        self.subclass = None


def namespace(origin):
    return origin.rpartition("\\")[0]


def same_class(php_name, hack_name, context):
    if php_name == hack_name:
        return True
    if "\\" not in php_name and "\\" in hack_name:
        return hack_name == namespace(context.php_origin) + "\\" + php_name
    if "\\" not in hack_name and "\\" in php_name:
        return php_name == namespace(context.hack_origin) + "\\" + hack_name
    return False


def members(node):
    return node[1] if node[0] == "union" else (node,)


def unbounded_template(node, context):
    return (node[0] == "name" and node[1] in context.php_generics
            and context.php_generics[node[1]] in {None, "mixed"})


def match(php, hack, context):
    """Whether the Hack tree is a sound translation of the PHP tree (in narrowing
    mode: a subset of it)."""
    if context.narrow and php == ("name", "mixed", ()):
        return True
    if (context.parameter and hack == ("name", "mixed", ())
            and any(unbounded_template(member, context) for member in members(php))):
        return True
    if php[0] != "union" and hack[0] != "union":
        return match_leaf(php, hack, context)
    for expected in members(php) if not context.narrow else ():
        if expected == ("name", "null", ()) and ("name", "mixed", ()) in members(hack):
            continue
        if not any(attempt(expected, actual, context) for actual in members(hack)):
            return False
    for actual in members(hack):
        if actual == ("name", "null", ()) and ("name", "mixed", ()) in members(php):
            continue
        if not any(attempt(expected, actual, context) for expected in members(php)):
            return False
    return True


def attempt(php, hack, context):
    """Match, keeping type parameter renamings only when the match succeeds."""
    saved = dict(context.renaming), dict(context.class_renaming)
    if match(php, hack, context):
        return True
    context.renaming = saved[0]
    context.class_renaming.clear()
    context.class_renaming.update(saved[1])
    return False


def rename(php_name, hack_name, context):
    """Type parameters match when one renaming holds: method parameters within the
    method, class parameters by position or else across every method of the class
    declared by the same pair of PHP and Hack classes."""
    php_method, hack_method = php_name in context.php_generics, hack_name in context.hack_generics
    if php_method != hack_method:
        return False
    if php_method:
        renaming, key, value = context.renaming, ("php", php_name), ("hack", hack_name)
    else:
        php_classes, hack_classes = context.php_class_generics, context.hack_class_generics
        if len(php_classes) == len(hack_classes):
            return php_classes.index(php_name) == hack_classes.index(hack_name)
        renaming = context.class_renaming
        # One renaming per pair of declaring classes, so a forwarded or inherited
        # declaration may bind the same Hack parameter under its own PHP name.
        pair = (context.php_origin, context.hack_origin)
        key, value = ("php", pair, php_name), ("hack", pair, hack_name)
    if renaming.get(key, value) != value or renaming.get(value, key) != key:
        return False
    renaming[key], renaming[value] = value, key
    return True


def match_args(php_args, hack_args, context):
    if not php_args:
        return True
    return len(php_args) == len(hack_args) and all(
        p == ("any",) or match(p, h, context) for p, h in zip(php_args, hack_args))


def match_leaf(php, hack, context):
    if php[0] == "any":
        return True
    if context.narrow and narrow_leaf(php, hack, context):
        return True
    if php[0] != hack[0]:
        return match_array(php, hack, context)
    if php[0] in {"opaque", "callable"}:
        return php == hack
    if php[0] == "tuple":
        return len(php[1]) == len(hack[1]) and all(match(p, h, context) for p, h in zip(php[1], hack[1]))
    if php[0] == "shape":
        return (php[2] == hack[2] and [(k, o) for k, o, _ in php[1]] == [(k, o) for k, o, _ in hack[1]]
                and all(match(p[2], h[2], context) for p, h in zip(php[1], hack[1])))
    p, h = php[1], hack[1]
    php_var = p in context.php_generics or p in context.php_class_generics
    hack_var = h in context.hack_generics or h in context.hack_class_generics
    if php_var and hack_var:
        return rename(p, h, context)
    if hack_var:
        return p == "mixed" and h in context.hack_generics and context.hack_generics[h] in {None, "mixed"}
    if php_var:
        return (context.parameter and h == "mixed" and p in context.php_generics
                and context.php_generics[p] in {None, "mixed"})
    if p == "mixed" and h == "nonnull":
        return not context.parameter
    if p == "this":
        # PHPStan's static<A, B> fixes the class's own type arguments.
        if context.forwarded and context.static_target:
            return h == context.static_target and not php[2]
        if h == "this":
            classes = context.hack_class_generics
            return not php[2] or (len(php[2]) == len(classes) and all(
                match(arg, ("name", generic, ()), context) for arg, generic in zip(php[2], classes)))
        return context.hack_final and same_class(context.name, h, context) and (
            not php[2] or match_args(php[2], hack[2], context))
    if h == "this" and (p == "self" or same_class(p, context.php_origin, context)) and not context.forwarded:
        return True
    if p == "self":
        return same_class(context.php_origin, h, context)
    if p in {"array", "list", "iterable"} or h in HACK_ARRAYS | HACK_TRAVERSABLES:
        return match_array(php, hack, context)
    return same_class(p, h, context) and strictly(match_args, php[2], hack[2], context)


def strictly(check, php, hack, context):
    """Class type arguments are compared exactly even in narrowing mode: a Hack
    generic class need not be covariant in its parameters."""
    saved, context.narrow = context.narrow, False
    try:
        return check(php, hack, context)
    finally:
        context.narrow = saved


# Native classes and the native interfaces they implement (Hack source has no
# declarations for them, so the Hack-subclass check cannot see these).
NATIVE_IMPLEMENTS = {"DateTime": {"DateTimeInterface"}, "DateTimeImmutable": {"DateTimeInterface"}}


def narrow_leaf(php, hack, context):
    """Narrowing-mode leaves (NARROWING in the rules table): Hack's bottom types
    (`nothing`, and `noreturn` for a method that always throws), a
    class for PHP `object`, a class-name string for `string`, an enum name for
    `string` or `class-string` (type arguments compared exactly), a Hack subclass or
    implementation of the PHP class (NATIVE_IMPLEMENTS for native classes), and a
    Hack tuple or array for `iterable`."""
    if hack in {("name", "nothing", ()), ("name", "noreturn", ())}:
        return True
    if php[0] != "name":
        return False
    p = php[1]
    if hack[0] == "tuple" and p in {"iterable", "array", "list"} or (p.lower() == "traversable" and hack[0] == "tuple"):
        args = php[2]
        if not args:
            return True
        keyed = len(args) == 2 and p != "list"
        return ((not keyed or match(args[0], ("name", "int", ()), context))
                and all(match(args[-1], item, context) for item in hack[1]))
    if hack[0] != "name":
        return False
    h = hack[1]
    if p in {"iterable", "Traversable", "traversable"} and h in HACK_ARRAYS:
        args = php[2]
        as_array = ("name", "array", args)
        return match_array(as_array, hack, context)
    if p == "string" and h in {"classname", "enum", "enumname"}:
        return True
    if p == "classname" and h in {"enum", "enumname"}:
        return not php[2] or strictly(match_args, php[2], hack[2], context)
    if p.lstrip("\\") in NATIVE_IMPLEMENTS.get(h.lstrip("\\"), ()):
        return True
    if (context.subclass is not None and (p == "object" or p not in BUILTINS) and h not in BUILTINS
            and h not in context.hack_generics and h not in context.hack_class_generics):
        return context.subclass(h, p, context) and (not php[2] or strictly(match_args, php[2], hack[2], context))
    return False


def match_array(php, hack, context):
    """PHP arrays and iterables against Hack arrays and Traversables (see the table)."""
    if php[0] == "tuple":
        return False
    if php[0] == "shape":
        return False
    if php[0] != "name":
        return False
    p, args = php[1], php[2]
    if p.lower() == "traversable":
        p = "iterable"
    if hack[0] in {"shape", "tuple"}:
        return p == "array" and not args
    if hack[0] != "name":
        return False
    h, hargs = hack[1], hack[2]
    if p == "iterable":
        if h not in HACK_TRAVERSABLES:
            return False
        if not args:
            return True
        if len(args) == 1:
            return match(args[0], hargs[-1], context) if hargs else False
        return h == "keyedtraversable" and match_args(args, hargs, context)
    if p == "list":
        return h in {"vec", "varray"} and match_args(args[-1:], hargs, context)
    if p != "array" or h not in HACK_ARRAYS:
        return False
    if not args:
        return True
    if not hargs:
        return False
    value = args[-1]
    if not match(value, hargs[-1], context):
        return False
    if len(args) == 1:
        return True
    key = args[0]
    if h in {"vec", "varray"}:
        return match(key, ("name", "int", ()), context)
    if h == "container":
        return False
    if h == "keyset":
        return match(key, hargs[0], context)
    return len(hargs) == 2 and match(key, hargs[0], context)


def substitute(node, mapping):
    """Replace alias parameters, and qualify the alias body's relative class names."""
    kind = node[0]
    if kind == "union":
        return union(substitute(member, mapping) for member in node[1])
    if kind == "tuple":
        return ("tuple", tuple(substitute(item, mapping) for item in node[1]))
    if kind == "shape":
        return ("shape", tuple((k, o, substitute(v, mapping)) for k, o, v in node[1]), node[2])
    if kind != "name":
        return node
    if node[1] in mapping["params"] and not node[2]:
        return mapping["params"][node[1]]
    name = relative_name(node[1], mapping["namespace"])
    if ("\\" not in name and name[:1].isupper() and name not in HH_AUTOIMPORTS
            and name.lower() not in BUILTINS | HACK_ARRAYS | HACK_TRAVERSABLES | UNION_ALIASES.keys()):
        name = mapping["namespace"] + "\\" + name if mapping["namespace"] else name
    return ("name", name, tuple(substitute(arg, mapping) for arg in node[2]))


def hack_expander(context):
    """Expand transparent Hack aliases (HACK_TYPE_ALIASES in the table)."""
    depth = [0]

    def expand(name, args):
        if not context.hack_aliases or depth[0] > 100:
            return None
        candidates = [name] if "\\" in name else [namespace(context.hack_origin) + "\\" + name, name]
        alias = next((context.hack_aliases[c] for c in candidates if c in context.hack_aliases), None)
        if alias is None or len(alias["params"]) != len(args):
            return None
        full = next(c for c in candidates if c in context.hack_aliases)
        depth[0] += 1
        return substitute(parse_type(alias["type"]),
                          {"params": dict(zip(alias["params"], args)), "namespace": namespace(full)})
    return expand


def qualify_relative(node, origin):
    """Resolve the namespace-relative qualified class names of one side's type tree
    (`Query\\Grammars\\Grammar` written in namespace Illuminate\\Database) against the
    namespace of the class that declares the method (relative_name)."""
    kind = node[0]
    if kind == "union":
        return union(qualify_relative(member, origin) for member in node[1])
    if kind == "tuple":
        return ("tuple", tuple(qualify_relative(item, origin) for item in node[1]))
    if kind == "shape":
        return ("shape", tuple((k, o, qualify_relative(v, origin)) for k, o, v in node[1]), node[2])
    if kind != "name":
        return node
    return ("name", relative_name(node[1], namespace(origin)),
            tuple(qualify_relative(arg, origin) for arg in node[2]))


def relative_name(name, prefix):
    """The full name of a class name written in namespace `prefix`, when it is a
    qualified relative name; any other name unchanged. Not relative: a name with a
    leading backslash (parity_source roots Hack imports this way), an HH\\ name (Hack
    resolves those globally), and a name starting with the namespace's own root
    (Illuminate\\...), which is how the pinned PHP snapshot spells imported names.
    An imported vendor name (Symfony\\...) left unrooted by that snapshot gains the
    prefix, but no class of the declaring namespace has that name, so it still
    cannot match a Hack class it does not name."""
    root = name.split("\\")[0]
    if prefix and "\\" in name and root not in {"", "HH", prefix.split("\\")[0]}:
        return prefix + "\\" + name
    return name


def trees(php_type, hack_type, context):
    """The canonical PHP and Hack trees of one parameter or return type."""
    hack = qualify_relative(parse_type(hack_type), context.hack_origin)
    if (not context.parameter and hack[0] == "name" and len(hack[2]) == 1
            and hack[1].lstrip("\\") in {"Awaitable", "HH\\Awaitable"}):
        hack = hack[2][0]
    php = qualify_relative(parse_type(php_type), context.php_origin)
    return canon(php, True), canon(hack, False, hack_expander(context))


def types_match(php_type, hack_type, context):
    """Whether a Hack parameter or return type (context.parameter) translates the PHP one."""
    return attempt(*trees(php_type, hack_type, context), context)


# ---------------------------------------------------------------------------
# Explained findings
#
# A finding stays in the raw total, but it is explained when one of these rules
# states why the difference is the port's design rather than a gap. Each rule is
# precise; anything it does not cover stays unresolved (or needs a reason recorded
# in parity/signature-reasons.tsv).
#
# NARROWING (types; the Hack type is a strict subset of the PHP type)
#
#  rule                              PHP                       Hack
#  --------------------------------  ------------------------  -----------------------------------------
#  {side}_narrowed_from_mixed        mixed                     any type: the typed design replaces mixed
#  {side}_narrowed                   A|B|C                     a union of members, each a translation or
#                                                              narrowing of one PHP member: a dropped
#                                                              union member (string-callable, class-string
#                                                              or array alternatives, null), an array or
#                                                              Traversable element narrowed (Hack arrays
#                                                              and Traversable are covariant), `nothing`
#                                                              or `noreturn` (a method that always throws),
#                                                              a tuple or Hack array for `iterable`, a
#                                                              classname<T> for `string`, an enum<T>
#                                                              (enumname) for `string` or
#                                                              class-string<T>, a Hack class
#                                                              for `object`, a Hack class that extends or
#                                                              implements the PHP class (class type
#                                                              arguments still compared exactly), and
#                                                              DateTime or DateTimeImmutable for
#                                                              DateTimeInterface
#  return_error_member_thrown        T|null, T|false (return)  T, when the Hack method body throws: the
#                                                              error result becomes an exception. A return
#                                                              dropping null or false without a throw in
#                                                              the body stays unresolved
#  return_conditional_branch         ($x is T ? A : B)         a translation or narrowing of one branch
#  parameter_null_default            T, with a null default    ?T, or a narrowing of T|null: PHP accepts the
#                                                              default null whatever the PHPDoc says, so
#                                                              Hack writes the null in the type
#
#  {side} is `parameter` (the typed design accepts fewer values; callers must
#  convert) or `return` (callers receive a subset; always safe for them).
#
# NON-TYPE RULES
#
#  by_reference_returned             a PHP by-reference parameter is a value parameter in Hack and the
#                                    Hack method returns a value: the design has no by-reference
#                                    parameters, so the result is returned instead
#  trailing_optional_parameters      Hack has more parameters, the PHP ones keep their names and order,
#                                    and every extra Hack parameter is optional and comes last
#  forwarded_call_as_static          PHP forwards the method through __call and __callStatic (a model
#                                    forwarding to its Eloquent builder), so it is callable both ways;
#                                    Hack generates a static per model
# ---------------------------------------------------------------------------


def narrows(php_type, hack_type, context):
    """Whether the Hack type is a subset of the PHP type (NARROWING). The context's
    type parameter renamings are left as they were."""
    saved = dict(context.renaming), dict(context.class_renaming), context.narrow
    context.narrow = True
    try:
        return match(*trees(php_type, hack_type, context), context)
    finally:
        context.renaming = saved[0]
        context.class_renaming.clear()
        context.class_renaming.update(saved[1])
        context.narrow = saved[2]


def conditional_branches(text):
    """The branches of a PHPStan conditional type `($x is T ? A : B)`, nested
    conditionals flattened; None for any other type."""
    text = display_type(text).strip()
    if not (text.startswith("(") and text.endswith(")")):
        return None
    inner = text[1:-1]
    if not re.match(r"\$\w+ is ", inner):
        return None
    depth, question = 0, None
    for index, char in enumerate(inner):
        if char in "([{<":
            depth += 1
        elif char in ")]}>":
            depth -= 1
        elif depth == 0 and inner[index:index + 3] == " ? " and question is None:
            question = index
        elif depth == 0 and inner[index:index + 3] == " : " and question is not None:
            branches = []
            for branch in (inner[question + 3:index], inner[index + 3:]):
                branches.extend(conditional_branches(branch) or [branch.strip()])
            return branches
    return None


def dropped_error_members(php_type, hack_tree):
    """The PHP error members (`null`, `false`) a Hack type no longer has."""
    php = parse_type(php_type)
    written = {m[1].lower() for m in members(php) if m[0] == "name"}
    hack = {m[1] for m in members(hack_tree) if m[0] == "name"}
    if "mixed" in hack or hack & {"nothing", "noreturn"}:
        return set()
    return ({"null"} & written - hack) | ({"false"} & written if "bool" not in hack else set())


def type_rule(php_type, hack_type, context, throws=False, null_default=False):
    """The NARROWING rule explaining a type finding, or None. null_default: the PHP
    parameter defaults to null (PARAMETER_NULL_DEFAULT)."""
    if not hack_type:
        return None
    if null_default and context.parameter and conditional_branches(php_type) is None:
        rule = type_rule(php_type, hack_type, context)
        nullable = php_type.strip() + "|null"
        if rule is None and (types_match(nullable, hack_type, context) or
                             type_rule(nullable, hack_type, context) is not None):
            return "parameter_null_default"
        return rule
    side = "parameter" if context.parameter else "return"
    branches = conditional_branches(php_type)
    if branches is not None:
        if not context.parameter and any(
                narrows(branch, hack_type, context) for branch in branches):
            return "return_conditional_branch"
        return None
    php, hack = trees(php_type, hack_type, context)
    if php == ("name", "mixed", ()):
        return side + "_narrowed_from_mixed"
    if not narrows(php_type, hack_type, context):
        return None
    if not context.parameter and dropped_error_members(php_type, hack):
        return "return_error_member_thrown" if throws else None
    return side + "_narrowed"



def normalize_default(value):
    if value in {"vec[]", "dict[]", "keyset[]", "array()", "shape()"}:
        return "[]"
    # Hack spells PHP's array literals vec[...]/dict[...] and may root a
    # global constant with a backslash; both are the same default.
    if value and re.fullmatch(r"(vec|dict|keyset)\[.*\]", value, re.S):
        return value[value.index("["):]
    if value and re.fullmatch(r"\\[A-Za-z_\\]*(::)?[A-Z_][A-Z0-9_]*", value):
        return value[1:]
    if value and re.fullmatch(r"-?\d+\.0", value):
        return value[:-2]
    if value and len(value) > 1 and value[0] in "'\"" and value[-1] == value[0] and "\\" not in value:
        return json.dumps(value[1:-1])
    return value


def normalize_signature(value):
    tokens = [token for token in tokenize(value) if token.kind != "doc"]
    return compact(token for index, token in enumerate(tokens)
                   if not (token.text == "," and index + 1 < len(tokens)
                           and tokens[index + 1].text in {")", "]", "}", ">"}))


def finding(kind, name, method, expected, actual):
    return {"id": f"{kind}:{name}::{method}", "kind": kind, "class": name,
            "method": method, "expected": expected, "actual": actual}


def by_reference_returned(expected, actual):
    """BY_REFERENCE_RETURNED: every by-reference difference is a PHP reference
    parameter taken by value in Hack, and the Hack method returns a value."""
    pairs = list(zip([p["by_reference"] for p in expected["parameters"]],
                     [p["by_reference"] for p in actual["parameters"]]))
    returned = (actual.get("return_type") or "").strip() not in {"", "void", "Awaitable<void>", "HH\\Awaitable<void>"}
    return returned and all(not h for p, h in pairs if p != h) and any(p and not h for p, h in pairs)


def trailing_optional_parameters(expected, actual):
    """TRAILING_OPTIONAL_PARAMETERS: Hack keeps the PHP parameters' names and order
    and adds only optional parameters after them."""
    ep, ap = expected["parameters"], actual["parameters"]
    return (len(ap) > len(ep) and [p["name"] for p in ep] == [p["name"] for p in ap[:len(ep)]]
            and all(p["optional"] and not p["variadic"] for p in ap[len(ep):]))


def forwarded_call_as_static(expected, actual, php):
    """FORWARDED_CALL_AS_STATIC: a PHP method forwarded through __call when the
    class also forwards __callStatic, declared static in Hack."""
    return (bool(expected.get("forwarded_from")) and actual["static"] and not expected["static"]
            and "__call" in php and "__callStatic" in php)


def compare(name, php, hack, canonical_hack=lambda value: value, static_target=None, hack_final=False,
            hack_aliases=None, explanations=None, throws=lambda name, method: False, subclass=None):
    """static_target: the FORWARDED_STATIC target of this class or an ancestor, if any.
    hack_final: whether the Hack declaration of the class is final.
    hack_aliases: transparent Hack type aliases by full name, from parity_source.type_aliases.
    explanations: a dict that receives the rule explaining a finding, by finding id.
    throws(name, hack_method): whether the Hack method body throws (return_error_member_thrown).
    subclass(hack_name, php_name, context): whether the Hack class extends or implements
    the PHP class (narrowing rules)."""
    findings, class_renaming = [], {}
    explanations = {} if explanations is None else explanations

    def explain(rule):
        if rule:
            explanations[findings[-1]["id"]] = rule
    for method, expected in sorted(php.items()):
        if expected["visibility"] == "private":
            continue
        actual = hack.get(method)
        if actual is None or actual["visibility"] == "private":
            findings.append(finding("missing_method", name, method,
                {"signature": normalize_signature(expected["signature"]), "visibility": expected["visibility"],
                 "origin": expected["origin"]}, None))
            continue
        for field in ["visibility", "static", "required", "variadic"]:
            if expected[field] != actual[field]:
                findings.append(finding(field, name, method, expected[field], actual[field]))
                if field == "static":
                    explain(forwarded_call_as_static(expected, actual, php) and "forwarded_call_as_static")
        ep, ap = expected["parameters"], actual["parameters"]
        if len(ep) != len(ap):
            findings.append(finding("parameter_count", name, method, len(ep), len(ap)))
            explain(trailing_optional_parameters(expected, actual) and "trailing_optional_parameters")
        for field in ["name", "default", "by_reference"]:
            length = min(len(ep), len(ap))
            e = [normalize_default(p[field]) if field == "default" else p[field] for p in ep[:length]]
            a = [normalize_default(canonical_hack(p[field])) if field == "default" else p[field] for p in ap[:length]]
            if e != a:
                findings.append(finding("parameter_" + field, name, method, e, a))
                if field == "by_reference":
                    explain(by_reference_returned(expected, actual) and "by_reference_returned")
        context = Context(name, expected, actual, static_target, hack_final, class_renaming, hack_aliases)
        context.subclass = subclass
        for index, (e, a) in enumerate(zip(ep, ap)):
            # An omitted PHP type is not evidence that a narrower Hack type is valid.
            # Preserve it in the signatures; explicit and documented types are checked.
            # A PHPDoc type refines the native one, so it is the one compared.
            et = e.get("doc_type") or e.get("type")
            at = canonical_hack(a.get("type"))
            if et and not types_match(et, at, context):
                findings.append(finding(f"parameter_type_{index}", name, method, display_type(et), display_type(at)))
                explain(type_rule(et, at, context, null_default=(e.get("default") or "").lower() == "null"))
        context.parameter = False
        et = expected.get("doc_return") or expected.get("return_type")
        at = canonical_hack(actual.get("return_type"))
        if et and not types_match(et, at, context):
            findings.append(finding("return_type", name, method, display_type(et), display_type(at)))
            explain(type_rule(et, at, context, throws(method, actual)))
    for method, actual in sorted(hack.items()):
        if method not in php and actual["visibility"] != "private":
            findings.append(finding("unexpected_method", name, method, None,
                {"signature": normalize_signature(canonical_hack(actual["signature"])),
                 "visibility": actual["visibility"], "origin": canonical_hack(actual["origin"])}))
    return findings


def compare_enum(name, php, hack, canonical_hack=lambda value: value):
    findings = []
    if php["backing_type"] != hack["backing_type"]:
        findings.append(finding("enum_backing_type", name, "<enum>", php["backing_type"], hack["backing_type"]))
    expected, actual = php["cases"], hack["cases"]
    for case, value in sorted(expected.items()):
        if case not in actual:
            findings.append(finding("enum_missing_case", name, case, value, None))
        elif normalize_default(value) != normalize_default(canonical_hack(actual[case])):
            findings.append(finding("enum_case_value", name, case, value, canonical_hack(actual[case])))
    for case in sorted(actual.keys() - expected.keys()):
        findings.append(finding("enum_unexpected_case", name, case, None, canonical_hack(actual[case])))
    return findings


def fingerprints(findings):
    return {item["id"]: hashlib.sha256(json.dumps(item, sort_keys=True).encode()).hexdigest()
            for item in findings}
