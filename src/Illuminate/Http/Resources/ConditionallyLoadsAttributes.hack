namespace Illuminate\Http\Resources;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Database\Eloquent\Model;
use type Illuminate\Http\Resources\Json\JsonResource;

/**
 * Laravel's conditional attribute helpers for resources.
 *
 * Hack differences:
 * - Laravel tells an omitted default from a given one with
 *   func_num_args(); here the defaults are variadic, so an omitted default
 *   is a MissingValue and a given one is used as is.
 * - Values are not passed through value(): Hack cannot call a Closure held
 *   as mixed, so pass the evaluated value. Callbacks that receive the
 *   loaded value (whenLoaded, whenCounted and the like) are typed.
 * - Merges sit at integer keys, as PHP numbers them in an array literal; a
 *   Hack dict literal needs the integer keys written out.
 * - The model helpers read the resource as an Eloquent model: whenHas()
 *   and whenAppended() return the attribute's serialized value from
 *   attributesToArray(), whenLoaded() reads the relation cached under the
 *   name, and whenCounted(), whenAggregated() and whenExistsLoaded() read
 *   the aggregate projected under Laravel's alias. Pivots are read from a
 *   relation cached under the accessor, since related models are not
 *   hydrated with a pivot attribute.
 */
trait ConditionallyLoadsAttributes {
    const string NOT_A_MODEL = 'The resource does not wrap an Eloquent model';

    // The cached PreserveKeys attribute values.
    protected static dict<string, bool> $cachedPreserveKeysAttributes = dict[];

    // Filter the given data, removing any optional values.
    protected function filter(
        KeyedContainer<arraykey, mixed> $data,
    ): KeyedContainer<arraykey, mixed> {
        $data = dict($data);
        $index = -1;
        foreach ($data as $key => $value) {
            $index++;
            if ($value is vec<_> || $value is dict<_, _>) {
                $data[$key] = $this->filter($value);
                continue;
            }
            if (\is_numeric($key) && $value is MergeValue) {
                return $this->mergeData(
                    $data,
                    $index,
                    $this->filter($value->data),
                    vec($value->data) === $value->data ||
                        (
                            $value->data is dict<_, _> &&
                            Vec\keys($value->data) ===
                                Vec\range(0, C\count($value->data) - 1)
                        ),
                );
            }
            if ($value is JsonResource && $value->resource is null) {
                $data[$key] = null;
            }
        }
        return $this->removeMissingValues($data);
    }

    // Merge the given data in at the given index.
    protected function mergeData(
        KeyedContainer<arraykey, mixed> $data,
        int $index,
        KeyedContainer<arraykey, mixed> $merge,
        bool $numericKeys,
    ): KeyedContainer<arraykey, mixed> {
        $before = Dict\take($data, $index);
        $after = Dict\drop($data, $index + 1);
        if ($numericKeys) {
            return $this->removeMissingValues(self::arrayMerge(
                self::arrayMerge($before, $merge),
                $this->filter(vec($after)),
            ));
        }
        $merged = dict($before);
        foreach ($merge as $key => $value) {
            if (!C\contains_key($merged, $key)) $merged[$key] = $value;
        }
        foreach ($this->filter($after) as $key => $value) {
            if (!C\contains_key($merged, $key)) $merged[$key] = $value;
        }
        return $this->removeMissingValues($merged);
    }

    // PHP's array_merge: integer keys are renumbered, string keys replace.
    private static function arrayMerge(
        KeyedContainer<arraykey, mixed> $first,
        KeyedContainer<arraykey, mixed> $second,
    ): dict<arraykey, mixed> {
        $merged = dict[];
        $next = 0;
        foreach (vec[$first, $second] as $part) {
            foreach ($part as $key => $value) {
                if ($key is int) {
                    $merged[$next] = $value;
                    $next++;
                } else {
                    $merged[$key] = $value;
                }
            }
        }
        return $merged;
    }

    // Remove the missing values from the filtered data.
    protected function removeMissingValues(
        KeyedContainer<arraykey, mixed> $data,
    ): KeyedContainer<arraykey, mixed> {
        $numericKeys = true;
        $kept = dict[];
        foreach ($data as $key => $value) {
            if (
                ($value is PotentiallyMissing && $value->isMissing()) ||
                (
                    $value is JsonResource &&
                    $value->resource is PotentiallyMissing &&
                    $value->resource->isMissing()
                )
            ) {
                continue;
            }
            $kept[$key] = $value;
            $numericKeys = $numericKeys && \is_numeric($key);
        }
        $class = static::class;
        if (!C\contains_key(static::$cachedPreserveKeysAttributes, $class)) {
            static::$cachedPreserveKeysAttributes[$class] = (
                new \ReflectionClass($class)
            )
                ->getAttributeClass(Attributes\PreserveKeys::class) is nonnull;
        }
        // Keys 0 to n-1 make a PHP list, which is a vec here.
        if (Vec\keys($kept) === Vec\range(0, C\count($kept) - 1))
            return vec($kept);
        if (static::$cachedPreserveKeysAttributes[$class]) return $kept;
        if (($this as JsonResource)->preserveKeys) return $kept;
        return $numericKeys ? vec($kept) : $kept;
    }

    // Retrieve a value if the given "condition" is truthy.
    protected function when(
        bool $condition,
        mixed $value,
        mixed ...$default
    ): mixed {
        if ($condition) return $value;
        return self::defaultValue($default);
    }

    // Retrieve a value if the given "condition" is falsy.
    public function unless(
        bool $condition,
        mixed $value,
        mixed ...$default
    ): mixed {
        return $this->when(!$condition, $value, ...$default);
    }

    // Merge a value into the array.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function merge(mixed $value): mixed {
        return $this->mergeWhen(true, $value);
    }

    // Merge a value if the given condition is truthy.
    protected function mergeWhen(
        bool $condition,
        mixed $value,
        mixed ...$default
    ): mixed {
        if ($condition) return new MergeValue($value);
        return C\is_empty($default)
            ? new MissingValue()
            : new MergeValue($default[0]);
    }

    // Merge a value unless the given condition is truthy.
    protected function mergeUnless(
        bool $condition,
        mixed $value,
        mixed ...$default
    ): mixed {
        return $this->mergeWhen(!$condition, $value, ...$default);
    }

    // Merge the given attributes of the resource's array form.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function attributes(vec<string> $attributes): MergeValue {
        $resource = $this->wrappedResource();
        invariant(
            $resource is \Illuminate\Contracts\Support\Arrayable<_, _>,
            'Only arrayable resources have attributes to merge',
        );
        return new MergeValue(Dict\filter_keys(
            $resource->toArray(),
            $key ==> C\contains($attributes, $key),
        ));
    }

    // Retrieve an attribute if it exists on the resource.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function whenHas(
        string $attribute,
        ?(function(mixed): mixed) $value = null,
        mixed ...$default
    ): mixed {
        $model = $this->wrappedResource();
        invariant($model is Model<_, _, _, _, _>, '%s', self::NOT_A_MODEL);
        if (!C\contains_key($model->getAttributes(), $attribute))
            return self::defaultValue($default);
        $current = $model->attributesToArray()[$attribute] ?? null;
        return $value is null ? $current : $value($current);
    }

    // Retrieve a model attribute if it is null.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function whenNull(mixed $value, mixed ...$default): mixed {
        return $this->when($value is null, $value, ...$default);
    }

    // Retrieve a model attribute if it is not null.
    protected function whenNotNull(mixed $value, mixed ...$default): mixed {
        return $this->when($value is nonnull, $value, ...$default);
    }

    // Retrieve an accessor when it has been appended.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function whenAppended(
        string $attribute,
        ?(function(mixed): mixed) $value = null,
        mixed ...$default
    ): mixed {
        $model = $this->wrappedResource();
        invariant($model is Model<_, _, _, _, _>, '%s', self::NOT_A_MODEL);
        if (!$model->hasAppended($attribute))
            return self::defaultValue($default);
        $current = $model->attributesToArray()[$attribute] ?? null;
        return $value is null ? $current : $value($current);
    }

    // Retrieve a relationship if it has been loaded. The callback receives
    // the loaded value; a loaded null is returned as null.
    protected function whenLoaded(
        string $relationship,
        ?(function(mixed): mixed) $value = null,
        mixed ...$default
    ): mixed {
        $model = $this->wrappedResource();
        invariant($model is Model<_, _, _, _, _>, '%s', self::NOT_A_MODEL);
        $relations = $model->getRelations();
        if (!C\contains_key($relations, $relationship))
            return self::defaultValue($default);
        $loaded = $relations[$relationship];
        if ($value is null || $loaded is null) return $loaded;
        return $value($loaded);
    }

    // Retrieve a relationship count if it exists.
    public function whenCounted(
        string $relationship,
        ?(function(mixed): mixed) $value = null,
        mixed ...$default
    ): mixed {
        return $this->whenAggregate(
            self::snake($relationship).'_count',
            $value,
            $default,
        );
    }

    // Retrieve a relationship aggregated value if it exists.
    public function whenAggregated(
        string $relationship,
        string $column,
        string $aggregate,
        ?(function(mixed): mixed) $value = null,
        mixed ...$default
    ): mixed {
        return $this->whenAggregate(
            self::snake($relationship).'_'.$aggregate.'_'.$column,
            $value,
            $default,
        );
    }

    // Retrieve a relationship existence check if it exists.
    public function whenExistsLoaded(
        string $relationship,
        ?(function(mixed): mixed) $value = null,
        mixed ...$default
    ): mixed {
        return $this->whenAggregate(
            self::snake($relationship).'_exists',
            $value,
            $default,
        );
    }

    private function whenAggregate(
        string $attribute,
        ?(function(mixed): mixed) $value,
        vec<mixed> $default,
    ): mixed {
        $model = $this->wrappedResource();
        invariant($model is Model<_, _, _, _, _>, '%s', self::NOT_A_MODEL);
        $attributes = $model->attributesToArray();
        if (!C\contains_key($attributes, $attribute))
            return self::defaultValue($default);
        $current = $attributes[$attribute];
        if ($value is null || $current is null) return $current;
        return $value($current);
    }

    // Execute a callback if the given pivot table has been loaded.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function whenPivotLoaded(
        string $table,
        mixed $value,
        mixed ...$default
    ): mixed {
        return $this->whenPivotLoadedAs('pivot', $table, $value, ...$default);
    }

    // Execute a callback if the given pivot table with a custom accessor
    // has been loaded.
    protected function whenPivotLoadedAs(
        string $accessor,
        string $table,
        mixed $value,
        mixed ...$default
    ): mixed {
        return $this->when(
            $this->hasPivotLoadedAs($accessor, $table),
            $value,
            ...$default
        );
    }

    // Determine if the resource has the specified pivot table loaded.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function hasPivotLoaded(string $table): bool {
        return $this->hasPivotLoadedAs('pivot', $table);
    }

    // Determine if the resource has the specified pivot table loaded with a
    // custom accessor. The table is a table name or the pivot model's class.
    protected function hasPivotLoadedAs(string $accessor, string $table): bool {
        $resource = $this->wrappedResource();
        if (!($resource is Model<_, _, _, _, _>)) return false;
        $pivot = $resource->getRelations()[$accessor] ?? null;
        return $pivot is Model<_, _, _, _, _> &&
            (\get_class($pivot) === $table || $pivot->getTable() === $table);
    }

    // Transform the given value if it is present, as Laravel's transform()
    // helper does.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function transform(
        mixed $value,
        (function(mixed): mixed) $callback,
        mixed ...$default
    ): mixed {
        if (!self::blank($value)) return $callback($value);
        return C\is_empty($default) ? new MissingValue() : $default[0];
    }

    private static function defaultValue(vec<mixed> $default): mixed {
        return C\is_empty($default) ? new MissingValue() : $default[0];
    }

    // Laravel's blank() helper.
    private static function blank(mixed $value): bool {
        if ($value is null) return true;
        if ($value is string) return Str\trim($value) === '';
        if ($value is num || $value is bool) return false;
        if ($value is Container<_>) return C\is_empty($value);
        if ($value is \Countable) return $value->count() === 0;
        return false;
    }

    private static function snake(string $value): string {
        return \Illuminate\Support\Str::snake($value);
    }

    // The resource's value; the trait is used by JsonResource only.
    private function wrappedResource(): mixed {
        return ($this as JsonResource)->resource;
    }
}
