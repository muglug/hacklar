namespace Illuminate\JsonSchema\Types;

// Laravel's Illuminate\JsonSchema\Types\BooleanType.
final class BooleanType extends Type {
    // Set the type's default value.
    public function default(bool $value): this {
        $this->default = $value;

        return $this;
    }
}
