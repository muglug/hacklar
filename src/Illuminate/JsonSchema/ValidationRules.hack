namespace Illuminate\JsonSchema;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\JsonSchema\SchemaValue;
use type HackCompat\Validation\RuleValue;
use type Illuminate\JsonSchema\Rules\{
    DistinctArrayItems,
    MatchesAnyOf,
    MatchesEnum,
    RejectEmptyString,
};
use type Illuminate\JsonSchema\Types\Type;
use type Illuminate\Validation\Rule;

// A schema to build rules from: a type, or its array form.
case type SchemaInput = Type | dict<string, mixed>;

// Laravel's Illuminate\JsonSchema\ValidationRules. The rules are lists of
// rule strings and rule objects (Hacklar\Rule) keyed by attribute, ready
// for the Validator.
final class ValidationRules {
    // The number of schema fragments converted so far.
    protected int $nodes = 0;

    // Get the validation rules for the properties of the given object
    // schema.
    public static function for(
        SchemaInput $schema,
    ): dict<string, vec<\Hacklar\Rule>> {
        return (new self())->properties(
            $schema is Type ? $schema->toArray() : $schema,
        );
    }

    // Get the rules for each property of an object schema, keyed under the
    // given prefix.
    protected function properties(
        dict<string, mixed> $schema,
        ?string $prefix = null,
    ): dict<string, vec<\Hacklar\Rule>> {
        $required = Vec\map(
            SchemaValue::values($schema['required'] ?? null),
            $name ==> SchemaValue::string($name),
        );

        $rules = dict[];

        foreach (
            SchemaValue::schema($schema['properties'] ?? null) as
                $name => $property
        ) {
            $attribute = Str\replace($name, '.', '\\.');

            if ($prefix is nonnull) {
                $attribute = $prefix.'.'.$attribute;
            }

            $rules = self::union(
                $rules,
                $this->rules(
                    SchemaValue::schema($property),
                    $attribute,
                    C\contains($required, $name),
                    $prefix is nonnull,
                ),
            );
        }

        return $rules;
    }

    // Get the rules for one value and everything nested inside it.
    protected function rules(
        dict<string, mixed> $schema,
        string $attribute,
        bool $required,
        bool $nested = false,
    ): dict<string, vec<\Hacklar\Rule>> {
        $this->nodes++;
        if ($this->nodes > JsonSchema::MAX_NODES) {
            throw new \InvalidArgumentException(
                'The JSON Schema is too large to convert to validation rules; it expands beyond ['.
                JsonSchema::MAX_NODES.
                '] fragments.',
            );
        }

        $rules = $this->presenceRules($schema, $required, $nested);

        $anyOf = $schema['anyOf'] ?? null;
        if ($anyOf is nonnull) {
            return dict[
                $attribute => Vec\concat(
                    $rules,
                    vec[$this->anyOf(SchemaValue::values($anyOf))],
                    $this->enumRules($schema),
                ),
            ];
        }

        $types = $this->types($schema);

        if (C\count($types) > 1) {
            $branches = Vec\map($types, $type ==> {
                $branch = $schema;
                $branch['type'] = $type;
                return $branch;
            });

            return dict[
                $attribute => Vec\concat($rules, vec[$this->anyOf($branches)]),
            ];
        }

        $type = $types[0] ?? null;

        return self::union(
            dict[
                $attribute =>
                    Vec\concat($rules, $this->typeRules($type, $schema)),
            ],
            $this->nestedRules($type, $schema, $attribute),
        );
    }

    // Get the rules that decide when the value must be present.
    protected function presenceRules(
        dict<string, mixed> $schema,
        bool $required,
        bool $nested,
    ): vec<\Hacklar\Rule> {
        $nullable = $this->isNullable($schema);

        if ($required && !$nested) {
            return $nullable
                ? vec['present', 'nullable', new RejectEmptyString()]
                : vec['required'];
        }

        if ($nullable) {
            return vec['sometimes', 'nullable', new RejectEmptyString()];
        }

        // A nested required key is enforced by its parent's
        // "required_array_keys", so an absent parent passes...
        return $required
            ? vec['sometimes', 'filled']
            : vec['sometimes', new RejectEmptyString()];
    }

    // Get the rules for the items or properties nested inside the value.
    protected function nestedRules(
        ?string $type,
        dict<string, mixed> $schema,
        string $attribute,
    ): dict<string, vec<\Hacklar\Rule>> {
        if ($type === 'object') {
            return $this->properties($schema, $attribute);
        }

        if ($type !== 'array') {
            return dict[];
        }

        $items = $schema['items'] ?? null;
        $rules = $items is nonnull
            ? $this->rules(SchemaValue::schema($items), $attribute.'.*', false)
            : dict[];

        if (SchemaValue::truthy($schema['uniqueItems'] ?? false)) {
            $key = $attribute.'.*';
            $rules[$key] =
                Vec\concat($rules[$key] ?? vec[], vec['distinct:strict']);
        }

        return $rules;
    }

    // Get the rules a value of the given type must pass.
    protected function typeRules(
        ?string $type,
        dict<string, mixed> $schema,
    ): vec<\Hacklar\Rule> {
        switch ($type) {
            case 'string':
                $rules = Vec\concat(vec['string'], $this->stringRules($schema));
                break;
            case 'integer':
                $rules =
                    Vec\concat(vec['integer'], $this->numberRules($schema));
                break;
            case 'number':
                $rules =
                    Vec\concat(vec['numeric'], $this->numberRules($schema));
                break;
            case 'boolean':
                $rules = vec['boolean'];
                break;
            case 'array':
                $rules = $this->arrayRules($schema);
                break;
            case 'object':
                $rules = $this->objectRules($schema);
                break;
            default:
                $rules = vec[];
        }

        return Vec\concat($rules, $this->enumRules($schema));
    }

    // Get the length, pattern, and format rules for a string schema.
    protected function stringRules(dict<string, mixed> $schema): vec<string> {
        $rules = $this->bounds($schema, 'minLength', 'maxLength');

        $pattern = $schema['pattern'] ?? null;
        if ($pattern is nonnull) {
            $rules[] = 'regex:/'.
                $this->escapeDelimiter(SchemaValue::string($pattern)).
                '/u';
        }

        $format = $schema['format'] ?? null;

        return Vec\concat(
            $rules,
            $this->formatRules($format is string ? $format : null),
        );
    }

    // Get the rules for the given string format.
    protected function formatRules(?string $format): vec<string> {
        switch ($format) {
            case 'email':
                return vec['email'];
            case 'uri':
            case 'url':
                return vec['url'];
            case 'uuid':
                return vec['uuid'];
            case 'date':
                return vec['date_format:Y-m-d'];
            case 'date-time':
                return vec[
                    'regex:/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$/i',
                    'date',
                ];
            default:
                return vec[];
        }
    }

    // Get the bound and "multiple_of" rules for a numeric schema.
    protected function numberRules(dict<string, mixed> $schema): vec<string> {
        $rules = $this->bounds($schema, 'minimum', 'maximum');

        $exclusiveMinimum = $schema['exclusiveMinimum'] ?? null;
        if ($exclusiveMinimum is nonnull && \is_numeric($exclusiveMinimum)) {
            $rules[] = 'gt:'.SchemaValue::string($exclusiveMinimum);
        }

        $exclusiveMaximum = $schema['exclusiveMaximum'] ?? null;
        if ($exclusiveMaximum is nonnull && \is_numeric($exclusiveMaximum)) {
            $rules[] = 'lt:'.SchemaValue::string($exclusiveMaximum);
        }

        $multipleOf = $schema['multipleOf'] ?? null;
        if ($multipleOf is nonnull) {
            $rules[] = 'multiple_of:'.SchemaValue::string($multipleOf);
        }

        return $rules;
    }

    // Get the rules an array value must pass.
    protected function arrayRules(
        dict<string, mixed> $schema,
    ): vec<\Hacklar\Rule> {
        $rules = Vec\concat(
            vec['list'],
            $this->bounds($schema, 'minItems', 'maxItems'),
        );

        if (SchemaValue::truthy($schema['uniqueItems'] ?? false)) {
            $rules[] = new DistinctArrayItems();
        }

        return $rules;
    }

    // Get the rules an object value must pass.
    protected function objectRules(dict<string, mixed> $schema): vec<string> {
        $rules = vec['array'];

        if (($schema['additionalProperties'] ?? null) === false) {
            $keys = SchemaValue::keys($schema['properties'] ?? null);

            $rules = C\is_empty($keys)
                ? vec['array', 'max:0']
                : vec['array:'.$this->parameters($keys)];
        }

        $required = SchemaValue::values($schema['required'] ?? null);
        if (!C\is_empty($required)) {
            $rules[] = 'required_array_keys:'.
                $this->parameters(
                    Vec\map($required, $name ==> SchemaValue::string($name)),
                );
        }

        return $rules;
    }

    // Get the rule that restricts the value to the schema's enumerated
    // values.
    protected function enumRules(
        dict<string, mixed> $schema,
    ): vec<\Hacklar\Rule> {
        $enum = $schema['enum'] ?? null;
        if ($enum is null) {
            return vec[];
        }

        $values = SchemaValue::values($enum);

        return C\any($values, $value ==> SchemaValue::isArray($value))
            ? vec[new MatchesEnum($values)]
            : vec[
                Rule::in(Vec\map($values, $value ==> self::ruleValue($value))),
            ];
    }

    // An enumerated value as a rule value: a scalar or null.
    private static function ruleValue(mixed $value): RuleValue {
        if (
            $value is null ||
            $value is arraykey ||
            $value is float ||
            $value is bool
        ) {
            return $value;
        }

        return SchemaValue::string($value);
    }

    // Get the rule that passes when the value matches any of the given
    // schemas.
    protected function anyOf(vec<mixed> $schemas): MatchesAnyOf {
        $schemas = Vec\filter(
            Vec\map($schemas, $schema ==> SchemaValue::schema($schema)),
            $schema ==> ($schema['type'] ?? null) !== 'null',
        );

        return new MatchesAnyOf(
            Vec\map($schemas, $schema ==> $this->rules($schema, 'value', true)),
        );
    }

    // Get the "min" and "max" rules for the given schema keywords.
    protected function bounds(
        dict<string, mixed> $schema,
        string $min,
        string $max,
    ): vec<string> {
        $rules = vec[];

        $lower = $schema[$min] ?? null;
        if ($lower is nonnull) {
            $rules[] = 'min:'.SchemaValue::string($lower);
        }

        $upper = $schema[$max] ?? null;
        if ($upper is nonnull) {
            $rules[] = 'max:'.SchemaValue::string($upper);
        }

        return $rules;
    }

    // Get the types the schema allows, other than "null".
    protected function types(dict<string, mixed> $schema): vec<string> {
        return Vec\filter(
            Vec\map(
                self::wrap($schema['type'] ?? null),
                $type ==> SchemaValue::string($type),
            ),
            $type ==> $type !== 'null',
        );
    }

    // Determine if the schema allows a null value.
    protected function isNullable(dict<string, mixed> $schema): bool {
        return C\contains(self::wrap($schema['type'] ?? null), 'null') ||
            C\any(
                SchemaValue::values($schema['anyOf'] ?? null),
                $branch ==> SchemaValue::isArray($branch) &&
                    (SchemaValue::schema($branch)['type'] ?? null) === 'null',
            );
    }

    // Join the given values into a quoted rule parameter list.
    protected function parameters(vec<string> $values): string {
        return Str\join(
            Vec\map($values, $value ==> '"'.Str\replace($value, '"', '""').'"'),
            ',',
        );
    }

    // Escape each "/" in the pattern that is not already escaped by an odd
    // number of backslashes.
    protected function escapeDelimiter(string $pattern): string {
        return (string)\preg_replace(
            '~(?<!\\\\)((?:\\\\\\\\)*)/~',
            '$1\\/',
            $pattern,
        );
    }

    // Laravel's Arr::wrap: null as an empty list, a list as its values and
    // anything else as a one-item list.
    private static function wrap(mixed $value): vec<mixed> {
        if ($value is null) {
            return vec[];
        }

        return SchemaValue::isArray($value)
            ? SchemaValue::values($value)
            : vec[$value];
    }

    // PHP's array union ($left + $right): the keys of $right that $left
    // does not have are added.
    private static function union(
        dict<string, vec<\Hacklar\Rule>> $left,
        dict<string, vec<\Hacklar\Rule>> $right,
    ): dict<string, vec<\Hacklar\Rule>> {
        foreach ($right as $key => $rules) {
            if (!C\contains_key($left, $key)) {
                $left[$key] = $rules;
            }
        }

        return $left;
    }
}
