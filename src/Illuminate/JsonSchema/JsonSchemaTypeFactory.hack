namespace Illuminate\JsonSchema;

use type Illuminate\Contracts\JsonSchema\{
    AnyOfSchemas,
    JsonSchema as JsonSchemaContract,
    ObjectProperties,
};

// Laravel's Illuminate\JsonSchema\JsonSchemaTypeFactory. Laravel's factory
// also extends JsonSchema; Hack does not let an instance method share a
// name with an inherited static one, so here it only implements the
// contract.
final class JsonSchemaTypeFactory implements JsonSchemaContract {
    // Create a new object schema instance.
    public function object(
        ObjectProperties $properties = dict[],
    ): Types\ObjectType {
        if (!($properties is dict<_, _>)) {
            $properties = $properties($this);
        }

        return new Types\ObjectType($properties);
    }

    // Create a new array property instance.
    public function array(): Types\ArrayType {
        return new Types\ArrayType();
    }

    // Create a new string property instance.
    public function string(): Types\StringType {
        return new Types\StringType();
    }

    // Create a new integer property instance.
    public function integer(): Types\IntegerType {
        return new Types\IntegerType();
    }

    // Create a new number property instance.
    public function number(): Types\NumberType {
        return new Types\NumberType();
    }

    // Create a new boolean property instance.
    public function boolean(): Types\BooleanType {
        return new Types\BooleanType();
    }

    // Create a new multi-type union instance.
    public function union(vec<arraykey> $types): Types\UnionType {
        return new Types\UnionType($types);
    }

    // Create a new anyOf schema instance.
    public function anyOf(AnyOfSchemas $schemas): Types\AnyOfType {
        if (!($schemas is vec<_>)) {
            $schemas = $schemas($this);
        }

        return new Types\AnyOfType($schemas);
    }
}
