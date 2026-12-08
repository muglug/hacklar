namespace Illuminate\JsonSchema\Types;

// Laravel's Illuminate\JsonSchema\Types\AnyOfType.
final class AnyOfType extends Type {
    // Create a new anyOf type instance.
    public function __construct(protected vec<Type> $schemas) {}

    // Get the anyOf schemas.
    public function schemas(): vec<Type> {
        return $this->schemas;
    }

    <<__Override>>
    protected function ownAttributes(): dict<string, mixed> {
        return dict['schemas' => $this->schemas];
    }
}
