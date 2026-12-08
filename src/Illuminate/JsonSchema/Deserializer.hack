namespace Illuminate\JsonSchema;

use namespace HH\Lib\{C, Keyset, Math, Str, Vec};
use type HackCompat\JsonSchema\SchemaValue;

// Laravel's Illuminate\JsonSchema\Deserializer. Schemas are dicts keyed by
// string; a PHP array inside one may be a vec or a dict. Laravel calls the
// numeric setters by name ($type->{$method}); here each is called
// explicitly.
final class Deserializer {
    // The maximum number of schema fragments that may be expanded.
    const int MAX_NODES = JsonSchema::MAX_NODES;

    // The maximum depth of chained local "$ref" resolution.
    const int MAX_REF_DEPTH = 64;

    // The number of schema fragments expanded so far.
    protected int $nodes = 0;

    // The cache of resolved local "$ref" targets, keyed by reference.
    protected dict<string, dict<string, mixed>> $refCache = dict[];

    // Create a new deserializer instance.
    protected function __construct(protected dict<string, mixed> $root) {}

    // Deserialize the Laravel-supported JSON Schema subset into a type.
    public static function deserialize(
        dict<string, mixed> $schema,
    ): Types\Type {
        return (new self($schema))->build($schema);
    }

    // Build a type from the given schema fragment.
    protected function build(
        dict<string, mixed> $schema,
        vec<string> $refs = vec[],
    ): Types\Type {
        $this->nodes++;
        if ($this->nodes > self::MAX_NODES) {
            throw new \InvalidArgumentException(
                'The JSON Schema is too large to deserialize; it expands beyond ['.
                self::MAX_NODES.
                '] fragments.',
            );
        }

        list($schema, $refs) = $this->resolveRef($schema, $refs);

        $type = $this->buildAnyOfComposition($schema, $refs);
        if ($type is nonnull) {
            $this->applyCommon($type, $schema);

            return $type;
        }

        list($schema, $nullableFromUnion, $refs) =
            $this->normalizeUnions($schema, $refs);

        list($name, $names, $nullableFromType) = $this->resolveType($schema);

        if ($names is nonnull) {
            $this->ensureUnionConstraintsAreSupported($schema);

            $type = new Types\UnionType($names);
        } else {
            switch ($name) {
                case 'object':
                    $type = $this->buildObject($schema, $refs);
                    break;
                case 'array':
                    $type = $this->buildArray($schema, $refs);
                    break;
                case 'string':
                    $type = $this->buildString($schema);
                    break;
                case 'integer':
                    $type = $this->buildInteger($schema);
                    break;
                case 'number':
                    $type = $this->buildNumber($schema);
                    break;
                case 'boolean':
                    $type = new Types\BooleanType();
                    break;
                default:
                    throw new \InvalidArgumentException(
                        'Unsupported JSON Schema type ['.$name.'].',
                    );
            }
        }

        $this->applyCommon($type, $schema);

        if ($nullableFromUnion || $nullableFromType) {
            $type->nullable();
        }

        return $type;
    }

    // Build an anyOf composition unless it is the existing nullable
    // single-schema form.
    protected function buildAnyOfComposition(
        dict<string, mixed> $schema,
        vec<string> $refs = vec[],
    ): ?Types\AnyOfType {
        $anyOf = $schema['anyOf'] ?? null;
        if (!SchemaValue::isArray($anyOf)) {
            return null;
        }

        $nullable = false;
        $branches = vec[];

        foreach (SchemaValue::values($anyOf) as $branch) {
            if (!SchemaValue::isArray($branch)) {
                throw new \InvalidArgumentException(
                    'Unable to represent the schema for an anyOf branch; boolean schemas are not supported.',
                );
            }

            list($branch, $branchRefs) =
                $this->resolveRef(SchemaValue::schema($branch), $refs);

            if ($this->isNullBranch($branch)) {
                $nullable = true;
            } else {
                $branches[] = tuple($branch, $branchRefs);
            }
        }

        if ($nullable && C\count($branches) === 1) {
            return null;
        }

        $type = new Types\AnyOfType(Vec\map(
            $branches,
            $branch ==> $this->build($branch[0], $branch[1]),
        ));

        if ($nullable) {
            $type->nullable();
        }

        return $type;
    }

    // Build an object type from the given schema fragment.
    protected function buildObject(
        dict<string, mixed> $schema,
        vec<string> $refs = vec[],
    ): Types\ObjectType {
        $properties = dict[];
        $definitions = $schema['properties'] ?? null;

        if (SchemaValue::isArray($definitions)) {
            $required = SchemaValue::isArray($schema['required'] ?? null)
                ? Keyset\map(
                    SchemaValue::values($schema['required'] ?? null),
                    $name ==> SchemaValue::string($name),
                )
                : keyset[];

            foreach (SchemaValue::schema($definitions) as $key => $definition) {
                if (!SchemaValue::isArray($definition)) {
                    throw new \InvalidArgumentException(
                        'Unable to represent the schema for property ['.
                        $key.
                        ']; boolean schemas are not supported.',
                    );
                }

                $property =
                    $this->build(SchemaValue::schema($definition), $refs);

                if (C\contains_key($required, $key)) {
                    $property->required();
                }

                $properties[$key] = $property;
            }
        }

        $type = new Types\ObjectType($properties);

        if (($schema['additionalProperties'] ?? null) === false) {
            $type->withoutAdditionalProperties();
        }

        return $type;
    }

    // Build an array type from the given schema fragment.
    protected function buildArray(
        dict<string, mixed> $schema,
        vec<string> $refs = vec[],
    ): Types\ArrayType {
        $type = new Types\ArrayType();
        $items = $schema['items'] ?? null;

        if (
            $items is nonnull &&
            !(
                SchemaValue::isArray($items) &&
                C\is_empty(SchemaValue::values($items))
            )
        ) {
            if (!SchemaValue::isArray($items) || SchemaValue::isList($items)) {
                throw new \InvalidArgumentException(
                    'Tuple and boolean JSON Schema "items" are not supported.',
                );
            }

            $type->items($this->build(SchemaValue::schema($items), $refs));
        }

        $minItems = $schema['minItems'] ?? null;
        if ($minItems is nonnull) {
            $type->min(SchemaValue::int($minItems));
        }

        $maxItems = $schema['maxItems'] ?? null;
        if ($maxItems is nonnull) {
            $type->max(SchemaValue::int($maxItems));
        }

        $uniqueItems = $schema['uniqueItems'] ?? null;
        if ($uniqueItems is nonnull) {
            $type->unique(SchemaValue::truthy($uniqueItems));
        }

        return $type;
    }

    // Build a string type from the given schema fragment.
    protected function buildString(
        dict<string, mixed> $schema,
    ): Types\StringType {
        $type = new Types\StringType();

        $minLength = $schema['minLength'] ?? null;
        if ($minLength is nonnull) {
            $type->min(SchemaValue::int($minLength));
        }

        $maxLength = $schema['maxLength'] ?? null;
        if ($maxLength is nonnull) {
            $type->max(SchemaValue::int($maxLength));
        }

        $pattern = $schema['pattern'] ?? null;
        if ($pattern is nonnull) {
            $type->pattern(SchemaValue::string($pattern));
        }

        $format = $schema['format'] ?? null;
        if ($format is nonnull) {
            $type->format(SchemaValue::string($format));
        }

        return $type;
    }

    // Build an integer type from the given schema fragment.
    protected function buildInteger(
        dict<string, mixed> $schema,
    ): Types\IntegerType {
        $type = new Types\IntegerType();

        foreach ($this->numericBounds($schema) as $keyword => $value) {
            $value = $this->toInteger($value);
            switch ($keyword) {
                case 'minimum':
                    $type->min($value);
                    break;
                case 'maximum':
                    $type->max($value);
                    break;
                default:
                    $type->multipleOf($value);
            }
        }

        return $type;
    }

    // Build a number type from the given schema fragment.
    protected function buildNumber(
        dict<string, mixed> $schema,
    ): Types\NumberType {
        $type = new Types\NumberType();

        foreach ($this->numericBounds($schema) as $keyword => $value) {
            switch ($keyword) {
                case 'minimum':
                    $type->min($value);
                    break;
                case 'maximum':
                    $type->max($value);
                    break;
                default:
                    $type->multipleOf($value);
            }
        }

        return $type;
    }

    // The numeric bound keywords the schema sets, with their values. Laravel's
    // applyNumericBounds reads them and calls the setter of each by name.
    protected function numericBounds(
        dict<string, mixed> $schema,
    ): dict<string, num> {
        $bounds = dict[];

        foreach (vec['minimum', 'maximum', 'multipleOf'] as $keyword) {
            $given = $schema[$keyword] ?? null;
            if ($given is null) {
                continue;
            }

            $value = $this->toNumber($given);
            if ($value is null) {
                throw new \InvalidArgumentException(
                    'The JSON Schema ['.
                    $keyword.
                    '] constraint must be a number.',
                );
            }

            $bounds[$keyword] = $value;
        }

        return $bounds;
    }

    // Apply the keywords shared by every type to the given instance.
    protected function applyCommon(
        Types\Type $type,
        dict<string, mixed> $schema,
    ): void {
        $title = $schema['title'] ?? null;
        if ($title is nonnull) {
            $type->title(SchemaValue::string($title));
        }

        $description = $schema['description'] ?? null;
        if ($description is nonnull) {
            $type->description(SchemaValue::string($description));
        }

        $enum = $schema['enum'] ?? null;
        if (SchemaValue::isArray($enum)) {
            $type->enum(SchemaValue::values($enum));
        }

        if (C\contains_key($schema, 'default')) {
            $default = $schema['default'];
            if ($default is null) {
                throw new \InvalidArgumentException(
                    'A null JSON Schema [default] is not supported.',
                );
            }

            // The "default" setter is typed per concrete type, so set it
            // through the untyped setter...
            $type->defaultValue($default);
        }
    }

    // Resolve the base type name, or the member names of a multi-type
    // union, and whether the schema is nullable. Laravel returns a string
    // or an array of names in one slot.
    protected function resolveType(
        dict<string, mixed> $schema,
    ): (string, ?vec<string>, bool) {
        $type = $schema['type'] ?? null;
        $nullable = false;

        if (SchemaValue::isArray($type)) {
            $members = SchemaValue::values($type);
            $nullable = C\contains($members, 'null');

            $names = vec(Keyset\map(
                Vec\filter($members, $value ==> $value !== 'null'),
                $value ==> SchemaValue::string($value),
            ));

            if (C\count($names) > 1) {
                return tuple('', $names, $nullable);
            }

            $type = $names[0] ?? null;
        }

        $type ??= $this->inferType($schema);

        if (!($type is string)) {
            throw new \InvalidArgumentException(
                'Unable to determine the JSON Schema type for the given schema.',
            );
        }

        return tuple($type, null, $nullable);
    }

    // Infer the type name when "type" is absent but the shape is
    // unambiguous.
    protected function inferType(dict<string, mixed> $schema): ?string {
        $has = (string $key) ==> ($schema[$key] ?? null) is nonnull;

        if (
            $has('properties') ||
            $has('additionalProperties') ||
            $has('required')
        ) {
            return 'object';
        }
        if (
            $has('items') ||
            $has('minItems') ||
            $has('maxItems') ||
            $has('uniqueItems')
        ) {
            return 'array';
        }
        $enum = $schema['enum'] ?? null;
        if (SchemaValue::isArray($enum)) {
            return $this->inferEnumType(SchemaValue::values($enum));
        }
        if (
            $has('minLength') ||
            $has('maxLength') ||
            $has('pattern') ||
            $has('format')
        ) {
            return 'string';
        }
        if ($has('minimum') || $has('maximum') || $has('multipleOf')) {
            return 'number';
        }

        return null;
    }

    // Infer the scalar type shared by a homogeneous enum of scalars.
    protected function inferEnumType(vec<mixed> $enum): ?string {
        $resolved = null;

        foreach ($enum as $value) {
            if ($value is bool) {
                $current = 'boolean';
            } else if ($value is int) {
                $current = 'integer';
            } else if ($value is float) {
                $current = 'number';
            } else if ($value is string) {
                $current = 'string';
            } else {
                return null;
            }

            if ($resolved is null || $resolved === $current) {
                $resolved = $current;

                continue;
            }

            // A mix of integers and floats is still numeric; anything else
            // is ambiguous...
            $numeric = vec['integer', 'number'];
            if (
                C\contains($numeric, $resolved) &&
                C\contains($numeric, $current)
            ) {
                $resolved = 'number';

                continue;
            }

            return null;
        }

        return $resolved;
    }

    // Ensure a multi-type union carries no type-specific constraint
    // keywords.
    protected function ensureUnionConstraintsAreSupported(
        dict<string, mixed> $schema,
    ): void {
        $keywords = vec[
            'minLength',
            'maxLength',
            'pattern',
            'format',
            'minimum',
            'maximum',
            'multipleOf',
            'items',
            'minItems',
            'maxItems',
            'uniqueItems',
            'properties',
            'required',
            'additionalProperties',
        ];

        $unsupported = Vec\filter(
            $keywords,
            $keyword ==> C\contains_key($schema, $keyword),
        );

        if (!C\is_empty($unsupported)) {
            throw new \InvalidArgumentException(
                'Type-specific keywords ['.
                Str\join($unsupported, ', ').
                '] are not supported on a multi-type JSON Schema union.',
            );
        }
    }

    // Collapse "anyOf" / "oneOf" null branches into a single effective
    // schema.
    protected function normalizeUnions(
        dict<string, mixed> $schema,
        vec<string> $refs = vec[],
    ): (dict<string, mixed>, bool, vec<string>) {
        foreach (vec['anyOf', 'oneOf'] as $key) {
            $union = $schema[$key] ?? null;
            if (!SchemaValue::isArray($union)) {
                continue;
            }

            $nullable = false;
            $branches = vec[];

            foreach (SchemaValue::values($union) as $branch) {
                if (!SchemaValue::isArray($branch)) {
                    continue;
                }

                list($branch, $branchRefs) =
                    $this->resolveRef(SchemaValue::schema($branch), $refs);

                if ($this->isNullBranch($branch)) {
                    $nullable = true;
                } else {
                    $branches[] = tuple($branch, $branchRefs);
                }
            }

            if (!$nullable || C\count($branches) !== 1) {
                throw new \InvalidArgumentException(
                    'Only a nullable "'.
                    $key.
                    '" (a single schema plus a "null" branch) is supported.',
                );
            }

            list($branch, $branchRefs) = $branches[0];

            $merged = $schema;
            unset($merged[$key]);

            foreach ($merged as $siblingKey => $value) {
                if (
                    C\contains_key($branch, $siblingKey) &&
                    $branch[$siblingKey] !== $value
                ) {
                    throw new \InvalidArgumentException(
                        'Conflicting ['.
                        $siblingKey.
                        '] between a "'.
                        $key.
                        '" branch and its sibling keys.',
                    );
                }
            }

            foreach ($branch as $branchKey => $value) {
                $merged[$branchKey] = $value;
            }

            return tuple($merged, true, $branchRefs);
        }

        return tuple($schema, false, $refs);
    }

    // Determine if the given schema branch describes only the "null" type.
    protected function isNullBranch(dict<string, mixed> $branch): bool {
        $type = $branch['type'] ?? null;

        return $type === 'null' || $type === vec['null'];
    }

    // Resolve a local "$ref" against the root schema, merging sibling keys.
    protected function resolveRef(
        dict<string, mixed> $schema,
        vec<string> $refs = vec[],
    ): (dict<string, mixed>, vec<string>) {
        $ref = $schema['$ref'] ?? null;
        if (!($ref is string)) {
            return tuple($schema, $refs);
        }

        if (C\contains($refs, $ref)) {
            throw new \InvalidArgumentException(
                'Circular JSON Schema $ref ['.$ref.'] detected.',
            );
        }

        if (C\count($refs) >= self::MAX_REF_DEPTH) {
            throw new \InvalidArgumentException(
                'The JSON Schema nests "$ref" beyond ['.
                self::MAX_REF_DEPTH.
                '] levels.',
            );
        }

        $refs[] = $ref;

        $resolved = $this->lookupRef($ref);

        unset($schema['$ref']);

        foreach ($schema as $key => $value) {
            $resolved[$key] = $value;
        }

        return $this->resolveRef($resolved, $refs);
    }

    // Look up a local JSON pointer reference within the root schema.
    protected function lookupRef(string $ref): dict<string, mixed> {
        $cached = $this->refCache[$ref] ?? null;
        if ($cached is nonnull) {
            return $cached;
        }

        if ($ref === '#') {
            $this->refCache[$ref] = $this->root;

            return $this->root;
        }

        if (!Str\starts_with($ref, '#/')) {
            throw new \InvalidArgumentException(
                'Unable to resolve non-local JSON Schema $ref ['.$ref.'].',
            );
        }

        $target = $this->root;

        foreach (Str\split(Str\slice($ref, 2), '/') as $segment) {
            $segment = Str\replace_every(
                \rawurldecode($segment),
                dict['~1' => '/', '~0' => '~'],
            );

            $found = false;
            $next = null;
            if ($target is dict<_, _>) {
                if (C\contains_key($target, $segment)) {
                    $found = true;
                    $next = $target[$segment];
                } else {
                    $index = Str\to_int($segment);
                    if ($index is nonnull && C\contains_key($target, $index)) {
                        $found = true;
                        $next = $target[$index];
                    }
                }
            } else if ($target is vec<_>) {
                $index = Str\to_int($segment);
                if ($index is nonnull && C\contains_key($target, $index)) {
                    $found = true;
                    $next = $target[$index];
                }
            }

            if (!$found) {
                throw new \InvalidArgumentException(
                    'Unable to resolve JSON Schema $ref ['.$ref.'].',
                );
            }

            $target = $next;
        }

        if (!SchemaValue::isArray($target)) {
            throw new \InvalidArgumentException(
                'The JSON Schema $ref ['.$ref.'] does not point to a schema.',
            );
        }

        $resolved = SchemaValue::schema($target);
        $this->refCache[$ref] = $resolved;

        return $resolved;
    }

    // Normalize the given value to an integer or float, or null when not
    // numeric.
    protected function toNumber(mixed $value): ?num {
        if ($value is int || $value is float) {
            return $value;
        }

        if ($value is string && \is_numeric($value)) {
            return SchemaValue::number($value);
        }

        return null;
    }

    // Cast the given number to an integer, rejecting non-integer values.
    protected function toInteger(num $value): int {
        if ($value is float && Math\floor($value) !== $value) {
            throw new \InvalidArgumentException(
                'The JSON Schema integer constraint ['.
                (string)$value.
                '] must be an integer.',
            );
        }

        return (int)$value;
    }
}
