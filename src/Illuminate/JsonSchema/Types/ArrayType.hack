namespace Illuminate\JsonSchema\Types;

// Laravel's Illuminate\JsonSchema\Types\ArrayType.
final class ArrayType extends Type {
    // The minimum number of items (inclusive).
    protected ?int $minItems = null;

    // The maximum number of items (inclusive).
    protected ?int $maxItems = null;

    // The schema of the items contained in the array.
    protected ?Type $items = null;

    // Whether the array items must be unique.
    protected ?bool $uniqueItems = null;

    // Set the minimum number of items (inclusive).
    public function min(int $value): this {
        $this->minItems = $value;

        return $this;
    }

    // Set the maximum number of items (inclusive).
    public function max(int $value): this {
        $this->maxItems = $value;

        return $this;
    }

    // Set the schema for array items.
    public function items(Type $type): this {
        $this->items = $type;

        return $this;
    }

    // Indicate that the array items must be unique.
    public function unique(bool $unique = true): this {
        $this->uniqueItems = $unique ? true : null;

        return $this;
    }

    // Set the type's default value.
    public function default(vec<mixed> $value): this {
        $this->default = $value;

        return $this;
    }

    <<__Override>>
    protected function ownAttributes(): dict<string, mixed> {
        return dict[
            'minItems' => $this->minItems,
            'maxItems' => $this->maxItems,
            'items' => $this->items,
            'uniqueItems' => $this->uniqueItems,
        ];
    }
}
