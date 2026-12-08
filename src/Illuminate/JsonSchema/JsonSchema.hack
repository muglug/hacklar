namespace Illuminate\JsonSchema;

use type Illuminate\Contracts\JsonSchema\{AnyOfSchemas, ObjectProperties};
use type Illuminate\JsonSchema\Types\Type;

// A JSON Schema as a dict, the shape Laravel's array schemas take: nested
// objects are dicts and lists are vecs.
type SchemaArray = dict<string, mixed>;

// Laravel's Illuminate\JsonSchema\JsonSchema. Laravel forwards its static
// calls (JsonSchema::string(), ...) to a JsonSchemaTypeFactory through
// __callStatic; Hack has no magic static calls, so each factory method is
// declared here as a static method that delegates to the factory.
abstract class JsonSchema {
    // The maximum number of schema fragments that may be expanded when
    // deserializing or building rules.
    const int MAX_NODES = 20000;

    // Build a type from a raw array of the Laravel-supported JSON Schema
    // subset.
    public static function fromArray(SchemaArray $schema): Type {
        return Deserializer::deserialize($schema);
    }

    // Get the Laravel validation rules for the properties of the given
    // object schema.
    public static function rules(
        SchemaInput $schema,
    ): dict<string, vec<\Hacklar\Rule>> {
        return ValidationRules::for($schema);
    }

    // Create a new object schema instance.
    public static function object(
        ObjectProperties $properties = dict[],
    ): Types\ObjectType {
        return (new JsonSchemaTypeFactory())->object($properties);
    }

    // Create a new anyOf schema instance.
    public static function anyOf(AnyOfSchemas $schemas): Types\AnyOfType {
        return (new JsonSchemaTypeFactory())->anyOf($schemas);
    }

    // Create a new integer property instance.
    public static function integer(): Types\IntegerType {
        return new Types\IntegerType();
    }

    // Create a new number property instance.
    public static function number(): Types\NumberType {
        return new Types\NumberType();
    }

    // Create a new string property instance.
    public static function string(): Types\StringType {
        return new Types\StringType();
    }

    // Create a new boolean property instance.
    public static function boolean(): Types\BooleanType {
        return new Types\BooleanType();
    }

    // Create a new array property instance.
    public static function array(): Types\ArrayType {
        return new Types\ArrayType();
    }

    // Create a new multi-type union instance.
    public static function union(vec<arraykey> $types): Types\UnionType {
        return new Types\UnionType($types);
    }
}
