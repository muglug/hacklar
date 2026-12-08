namespace Illuminate\JsonSchema\Types;

// Laravel's Illuminate\JsonSchema\Types\NumberType.
final class NumberType extends Type {
    // The minimum value (inclusive).
    protected ?num $minimum = null;

    // The maximum value (inclusive).
    protected ?num $maximum = null;

    // The number the value must be a multiple of.
    protected ?num $multipleOf = null;

    // Set the minimum value (inclusive).
    public function min(num $value): this {
        $this->minimum = $value;

        return $this;
    }

    // Set the maximum value (inclusive).
    public function max(num $value): this {
        $this->maximum = $value;

        return $this;
    }

    // Set the number the value must be a multiple of.
    public function multipleOf(num $value): this {
        $this->multipleOf = $value;

        return $this;
    }

    // Set the type's default value.
    public function default(num $value): this {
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
