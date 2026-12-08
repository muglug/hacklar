namespace Illuminate\JsonSchema\Types;

use namespace HH\Lib\{C, Vec};

// Laravel's Illuminate\JsonSchema\Types\UnionType.
final class UnionType extends Type {
    // The JSON Schema primitive type names a union may be composed of.
    const vec<string> SUPPORTED =
        vec['string', 'integer', 'number', 'boolean', 'object', 'array'];

    // The union's member type names.
    protected vec<string> $types;

    // Create a new union type instance. Members are strings; other keys
    // are cast as Laravel's strval does so that they are refused by name.
    public function __construct(vec<arraykey> $types) {
        $names = Vec\map($types, $type ==> (string)$type);
        $nullable = C\contains($names, 'null');

        if ($nullable) {
            $names = Vec\filter($names, $name ==> $name !== 'null');
        }

        foreach ($names as $name) {
            if (!C\contains(self::SUPPORTED, $name)) {
                throw new \InvalidArgumentException(
                    'Unsupported JSON Schema type ['.
                    $name.
                    '] in a multi-type union.',
                );
            }
        }

        $this->types = Vec\unique($names);

        if ($nullable) {
            $this->nullable();
        }
    }

    // Get the union's member type names.
    public function types(): vec<string> {
        return $this->types;
    }

    <<__Override>>
    protected function ownAttributes(): dict<string, mixed> {
        return dict['types' => $this->types];
    }
}
