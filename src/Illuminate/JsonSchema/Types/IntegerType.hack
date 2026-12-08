namespace Illuminate\JsonSchema\Types;

// Laravel's Illuminate\JsonSchema\Types\IntegerType.
final class IntegerType extends Type {
    // The minimum value (inclusive).
    protected ?int $minimum = null;

    // The maximum value (inclusive).
    protected ?int $maximum = null;

    // The number the value must be a multiple of.
    protected ?int $multipleOf = null;

    // Set the minimum value (inclusive).
    public function min(int $value): this {
        $this->minimum = $value;

        return $this;
    }

    // Set the maximum value (inclusive).
    public function max(int $value): this {
        $this->maximum = $value;

        return $this;
    }

    // Set the number the value must be a multiple of.
    public function multipleOf(int $value): this {
        $this->multipleOf = $value;

        return $this;
    }

    // Set the type's default value.
    public function default(int $value): this {
        $this->default = $value;

        return $this;
    }

    <<__Override>>
    protected function ownAttributes(): dict<string, mixed> {
        return dict[
            'minimum' => $this->minimum,
            'maximum' => $this->maximum,
            'multipleOf' => $this->multipleOf,
        ];
    }
}
