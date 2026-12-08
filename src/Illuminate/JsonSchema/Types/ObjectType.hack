namespace Illuminate\JsonSchema\Types;

// Laravel's Illuminate\JsonSchema\Types\ObjectType.
final class ObjectType extends Type {
    // Whether additional properties are allowed.
    protected ?bool $additionalProperties = null;

    // Create a new object type instance.
    public function __construct(
        protected dict<string, Type> $properties = dict[],
    ) {}

    // Disallow additional properties.
    public function withoutAdditionalProperties(): this {
        $this->additionalProperties = false;

        return $this;
    }

    // Set the type's default value.
    public function default(dict<string, mixed> $value): this {
        $this->default = $value;

        return $this;
    }

    <<__Override>>
    protected function ownAttributes(): dict<string, mixed> {
        return dict[
            'additionalProperties' => $this->additionalProperties,
            'properties' => $this->properties,
        ];
    }
}
