namespace Illuminate\JsonSchema\Types;

use type Illuminate\JsonSchema\{JsonSchema, Serializer};

// Laravel's Illuminate\JsonSchema\Types\Type. Laravel's Serializer reads a
// type's protected properties with get_object_vars; Hack has no such
// reflection over private state, so attributes() returns them in
// declaration order (these first, then the subclass's own). Laravel's
// Deserializer assigns the protected $default directly because each
// subclass types its default() setter; here it calls defaultValue().
abstract class Type extends JsonSchema implements \StringishObject {
    // Whether the type is required.
    protected ?bool $required = null;

    // The type's title.
    protected ?string $title = null;

    // The type's description.
    protected ?string $description = null;

    // The default value for the type.
    protected mixed $default = null;

    // The set of allowed values for the type.
    protected ?vec<mixed> $enum = null;

    // Indicates if the type is nullable.
    protected ?bool $nullable = null;

    // Indicate that the type is required.
    public function required(bool $required = true): this {
        $this->required = $required ? true : null;

        return $this;
    }

    // Indicate that the type is optional.
    public function nullable(bool $nullable = true): this {
        $this->nullable = $nullable ? true : null;

        return $this;
    }

    // Set the type's title.
    public function title(string $value): this {
        $this->title = $value;

        return $this;
    }

    // Set the type's description.
    public function description(string $value): this {
        $this->description = $value;

        return $this;
    }

    // Restrict the value to one of the provided enumerated values. Laravel
    // also takes a BackedEnum class name; Hack cannot list an enum's cases
    // from a plain string, so pass its values instead:
    // ->enum(Status::getValues()).
    public function enum(Traversable<mixed> $values): this {
        // Keep order and allow complex values (arrays / objects) without
        // forcing uniqueness...
        $this->enum = vec($values);

        return $this;
    }

    // Set the type's default value whatever its concrete type. The
    // Deserializer uses it where Laravel writes the property directly.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent like the typed default() setters. */
    public function defaultValue(mixed $value): this {
        $this->default = $value;

        return $this;
    }

    // The type's attributes by name, in declaration order, as Laravel's
    // Serializer reads them with get_object_vars.
    final public function attributes(): dict<string, mixed> {
        $attributes = dict[
            'required' => $this->required,
            'title' => $this->title,
            'description' => $this->description,
            'default' => $this->default,
            'enum' => $this->enum,
            'nullable' => $this->nullable,
        ];

        foreach ($this->ownAttributes() as $key => $value) {
            $attributes[$key] = $value;
        }

        return $attributes;
    }

    // The attributes the subclass declares, in declaration order.
    protected function ownAttributes(): dict<string, mixed> {
        return dict[];
    }

    // Determine if the type is required.
    final public function isRequired(): bool {
        return $this->required === true;
    }

    // Determine if the type is nullable.
    final public function isNullable(): bool {
        return $this->nullable === true;
    }

    // Convert the type to an array.
    public function toArray(): dict<string, mixed> {
        return Serializer::serialize($this);
    }

    // Convert the type to its string representation.
    public function toString(): string {
        $json = \json_encode($this->toArray(), \JSON_PRETTY_PRINT);

        return $json is string ? $json : '';
    }

    // Convert the type to its string representation.
    public function __toString(): string {
        return $this->toString();
    }
}
