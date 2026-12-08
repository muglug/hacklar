namespace Illuminate\JsonSchema;

use namespace HH\Lib\{C, Dict, Vec};

// Laravel's Illuminate\JsonSchema\Serializer. It reads each type's
// attributes through Type::attributes() where Laravel uses get_object_vars,
// so the keys come out in the same order.
final abstract class Serializer {
    // The properties to ignore when serializing.
    const vec<string> IGNORE = vec['required', 'nullable'];

    // Serialize the given property to an array.
    public static function serialize(Types\Type $type): dict<string, mixed> {
        $attributes = $type->attributes();

        if ($type is Types\AnyOfType) {
            $anyOf =
                Vec\map($type->schemas(), $schema ==> self::serialize($schema));

            if (self::isNullable($type)) {
                $anyOf[] = dict['type' => 'null'];
            }

            $attributes['anyOf'] = $anyOf;
            unset($attributes['schemas']);

            return self::filter($attributes);
        }

        switch (\get_class($type)) {
            case nameof Types\ArrayType:
                $attributes['type'] = 'array';
                break;
            case nameof Types\BooleanType:
                $attributes['type'] = 'boolean';
                break;
            case nameof Types\IntegerType:
                $attributes['type'] = 'integer';
                break;
            case nameof Types\NumberType:
                $attributes['type'] = 'number';
                break;
            case nameof Types\ObjectType:
                $attributes['type'] = 'object';
                break;
            case nameof Types\StringType:
                $attributes['type'] = 'string';
                break;
            case nameof Types\UnionType:
                $attributes['type'] =
                    $type is Types\UnionType ? $type->types() : vec[];
                break;
            default:
                throw new \RuntimeException(
                    'Unsupported ['.\get_class($type).'] type.',
                );
        }

        unset($attributes['types']);

        if (self::isNullable($type)) {
            $name = $attributes['type'];
            $attributes['type'] = $name is vec<_>
                ? Vec\concat($name, vec['null'])
                : vec[$name, 'null'];
        }

        $attributes = self::filter($attributes);

        if ($type is Types\ObjectType) {
            $properties = Dict\map(
                ($attributes['properties'] ?? dict[]) as dict<_, _>,
                $property ==> $property as Types\Type,
            );

            if (C\is_empty($properties)) {
                unset($attributes['properties']);
            } else {
                $required = Vec\map(
                    Vec\keys(Dict\filter(
                        $properties,
                        $property ==> self::isRequired($property),
                    )),
                    $key ==> (string)$key,
                );

                if (!C\is_empty($required)) {
                    $attributes['required'] = $required;
                }

                $attributes['properties'] = Dict\map(
                    $properties,
                    $property ==> self::serialize($property),
                );
            }
        }

        if ($type is Types\ArrayType) {
            $items = $attributes['items'] ?? null;
            if ($items is Types\Type) {
                $attributes['items'] = self::serialize($items);
            }
        }

        return $attributes;
    }

    // Drop the ignored and null attributes.
    private static function filter(
        dict<string, mixed> $attributes,
    ): dict<string, mixed> {
        return Dict\filter_with_key(
            $attributes,
            ($key, $value) ==>
                !C\contains(self::IGNORE, $key) && $value is nonnull,
        );
    }

    // Determine if the given type is required.
    private static function isRequired(Types\Type $type): bool {
        return $type->isRequired();
    }

    // Determine if the given type is nullable.
    private static function isNullable(Types\Type $type): bool {
        return $type->isNullable();
    }
}
