namespace Illuminate\Contracts\JsonSchema;

use type Illuminate\JsonSchema\Types\{
    AnyOfType,
    ArrayType,
    BooleanType,
    IntegerType,
    NumberType,
    ObjectType,
    StringType,
    Type,
    UnionType,
};

// An object type's properties, or a closure that returns them given the
// schema factory.
case type ObjectProperties = dict<string, Type>
| (function(JsonSchema): dict<string, Type>);

// An anyOf type's schemas, or a closure that returns them given the schema
// factory.
case type AnyOfSchemas = vec<Type> | (function(JsonSchema): vec<Type>);

// Laravel's Illuminate\Contracts\JsonSchema\JsonSchema: the factory that
// builds JSON Schema types. Laravel's array|Closure parameters are the
// ObjectProperties and AnyOfSchemas case types.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract. */
interface JsonSchema {
    // Create a new object schema instance.
    public function object(ObjectProperties $properties = dict[]): ObjectType;

    // Create a new array property instance.
    public function array(): ArrayType;

    // Create a new string property instance.
    public function string(): StringType;

    // Create a new integer property instance.
    public function integer(): IntegerType;

    // Create a new number property instance.
    public function number(): NumberType;

    // Create a new boolean property instance.
    public function boolean(): BooleanType;

    // Create a new multi-type union instance.
    public function union(vec<arraykey> $types): UnionType;

    // Create a new anyOf schema instance.
    public function anyOf(AnyOfSchemas $schemas): AnyOfType;
}
