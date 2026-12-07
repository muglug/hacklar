namespace Hacklar\Database\Eloquent\Concerns;

use namespace HH\Lib\{C, Math, Str, Vec};
use type HH\EnumClass\Label;
use type Hacklar\Contracts\Database\Eloquent\CastsAttributes;
use type Hacklar\Contracts\Support\Arrayable;
use type Hacklar\Database\Eloquent\Attributes\{AppendSelection, Appends};
use type Hacklar\Database\Eloquent\Casts\Attribute;
use type Hacklar\{NamedColumn, Scalar};

case type AttributeSelection = null | string | vec<string>;
case type AttributeAccessor = (function(): mixed) | Attribute<mixed>;
newtype AttributeSetter<TFields> =
    (Label<TFields, NamedColumn>, (function(mixed): Scalar));
type ClassCastEntry = shape(
    'owner' => string,
    'stored' => Scalar,
    'cast' => nonnull,
    'value' => nonnull,
    'write' => (function()[]: Scalar),
);

trait HasAttributes<TFields> {
    private static dict<string, vec<string>> $declaredAppends = dict[];
    protected vec<string> $appends = vec[];
    private dict<string, \Hacklar\Scalar> $attributes = dict[];
    protected \Hacklar\RelationAggregateValues $relationAggregateValues =
        dict[];
    private dict<string, \Hacklar\Scalar> $original = dict[];
    private dict<string, \Hacklar\Scalar> $changes = dict[];
    private dict<string, \Hacklar\Scalar> $previous = dict[];
    private dict<string, \Hacklar\Scalar> $decodedPublicAttributes = dict[];
    private keyset<string> $resetPublicAttributes = keyset[];
    private dict<string, mixed> $attributeCastCache = dict[];
    private dict<string, ClassCastEntry> $classCastCache = dict[];
    private ?shape(
        'owner' => string,
        'raw' => dict<string, \Hacklar\Scalar>,
    ) $attributeCastSnapshot = null;

    const dict<string, \Hacklar\Scalar> PUBLIC_ATTRIBUTE_DEFAULTS = dict[];
    public static bool $snakeAttributes = true;

    abstract protected function column<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): \Hacklar\Column<T>;
    abstract public function getCasts(): dict<string, string>;
    abstract protected function castAttribute(string $key, mixed $value): mixed;
    abstract public function getHidden()[]: vec<string>;
    abstract public function getVisible()[]: vec<string>;

    protected function writePublicAttribute(
        string $_name,
        \Hacklar\RawRow $_attributes,
    )[write_props]: \Hacklar\Scalar {
        return null;
    }

    public function getAttribute<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): T {
        $column = $this->column($key);
        $name = $column->name();
        if (C\contains_key($this->classCastCache, $name))
            return $column->read($this->getAttributes());
        if (C\contains_key(static::PUBLIC_ATTRIBUTE_DEFAULTS, $name)) {
            $properties = \HH\object_prop_array($this, true);
            if (C\contains_key($properties, $name)) {
                $value = $properties[$name];
                if (
                    !C\contains($this->resetPublicAttributes, $name) ||
                    $value !== static::PUBLIC_ATTRIBUTE_DEFAULTS[$name]
                ) return $column->read(dict[$name => $value]);
            }
        }
        return $column->read($this->attributes);
    }

    public function setAttribute<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $value,
    ): this {
        $column = $this->column($key);
        foreach ($this->attributeSetters() as list($field, $setter)) {
            if ($field !== $key) continue;
            $this->setRawAttribute($column->name(), $setter($value));
            return $this;
        }
        $this->setRawAttribute($column->name(), $column->write($value));
        return $this;
    }

    protected function attributeSetters(): vec<AttributeSetter<TFields>> {
        return vec[];
    }

    protected function attributeSetter<<<__Enforceable>> reify TValue>(
        Label<TFields, \Hacklar\Column<TValue>> $key,
        (function(TValue): TValue) $setter,
    ): AttributeSetter<TFields> {
        $column = $this->column($key);
        return
            tuple($key, $value ==> $column->write($setter($value as TValue)));
    }

    protected function getClassCastableAttributeValue<
        TStored as Scalar,
        <<__Enforceable>> reify TValue as nonnull,
    >(
        Label<TFields, \Hacklar\Column<TStored>> $key,
        CastsAttributes<TStored, TValue> $caster,
    ): TValue {
        $column = $this->column($key);
        invariant(
            !$column->hasCustomEncoder(),
            'Value casts require a scalar storage column',
        );
        $name = $column->name();
        $raw = $this->getUncastAttributes();
        $stored = $raw[$name] ?? null;
        $cached = $this->classCastCache[$name] ?? null;
        $owner = \spl_object_hash($this) as string;
        if (
            $cached is nonnull &&
            $cached['owner'] === $owner &&
            C\contains_key($raw, $name) &&
            $cached['stored'] === $stored &&
            $cached['cast'] === $caster
        ) return $cached['value'] as TValue;

        $value = $caster->get($column->read($raw));
        $this->classCastCache[$name] =
            self::classCastEntry($owner, $stored, $caster, $value);
        return $value;
    }

    protected function setClassCastableAttribute<
        TStored as Scalar,
        TValue as nonnull,
    >(
        Label<TFields, \Hacklar\Column<TStored>> $key,
        CastsAttributes<TStored, TValue> $caster,
        TValue $value,
    ): this {
        $column = $this->column($key);
        invariant(
            !$column->hasCustomEncoder(),
            'Value casts require a scalar storage column',
        );
        $name = $column->name();
        $stored = $caster->set($value);
        $this->setRawAttribute($name, $stored);
        $this->classCastCache[$name] = self::classCastEntry(
            \spl_object_hash($this) as string,
            $stored,
            $caster,
            $value,
        );
        return $this;
    }

    private static function classCastEntry<
        TStored as Scalar,
        TValue as nonnull,
    >(
        string $owner,
        Scalar $stored,
        CastsAttributes<TStored, TValue> $caster,
        TValue $value,
    ): ClassCastEntry {
        return shape(
            'owner' => $owner,
            'stored' => $stored,
            'cast' => $caster,
            'value' => $value,
            'write' => ()[] ==> $caster->set($value),
        );
    }

    protected function setRawAttribute(
        string $name,
        \Hacklar\Scalar $value,
    )[write_props]: void {
        if (C\contains_key(static::PUBLIC_ATTRIBUTE_DEFAULTS, $name))
            $this->decodedPublicAttributes[$name] =
                $this->writePublicAttribute($name, dict[$name => $value]);
        $this->attributes[$name] = $value;
        unset($this->resetPublicAttributes[$name]);
        unset($this->attributeCastCache[$name]);
        unset($this->classCastCache[$name]);
    }

    public function getAttributes()[]: dict<string, \Hacklar\Scalar> {
        $attributes = $this->getUncastAttributes();
        if (C\is_empty($this->classCastCache)) return $attributes;
        return $this->mergeAttributesFromClassCasts(
            $attributes,
            \spl_object_hash($this) as string,
        );
    }

    public function __clone(): void {
        if (!C\is_empty($this->classCastCache)) {
            // Capture pending values as scalar columns before dropping shared objects.
            $uncast = $this->getUncastAttributes();
            $attributes = $this->mergeAttributesFromClassCasts($uncast, null);
            foreach ($this->classCastCache as $name => $_) {
                $value = $attributes[$name] ?? null;
                if ($value !== ($uncast[$name] ?? null))
                    $this->setRawAttribute($name, $value);
            }
        }
        $this->classCastCache = dict[];
        $this->attributeCastCache = dict[];
        $this->attributeCastSnapshot = null;
    }

    private function mergeAttributesFromClassCasts(
        dict<string, Scalar> $attributes,
        ?string $owner,
    )[]: dict<string, Scalar> {
        foreach ($this->classCastCache as $name => $entry) {
            if (
                ($owner is nonnull && $entry['owner'] !== $owner) ||
                !C\contains_key($attributes, $name) ||
                $entry['stored'] !== $attributes[$name]
            ) continue;
            $attributes[$name] = ($entry['write'])();
        }
        return $attributes;
    }

    private function getUncastAttributes()[]: dict<string, \Hacklar\Scalar> {
        $attributes = $this->attributes;
        $properties = \HH\object_prop_array($this, true);
        foreach (static::PUBLIC_ATTRIBUTE_DEFAULTS as $name => $default) {
            if (!C\contains_key($properties, $name)) continue;
            $value = \Hacklar\Value::scalar($properties[$name]);
            if (
                C\contains($this->resetPublicAttributes, $name) &&
                $value === $default
            )
                continue;
            if (
                !C\contains_key($attributes, $name) ||
                $value !== ($this->decodedPublicAttributes[$name] ?? null)
            ) $attributes[$name] = $value;
        }
        return $attributes;
    }

    public function attributesToArray(): dict<string, mixed> {
        $casts = $this->getCasts();
        $attributes = $this->getArrayableAttributes();
        $accessors = $this->attributeAccessors();
        if (C\any($accessors, $accessor ==> $accessor is Attribute<_>))
            $this->refreshAttributeCastCache();
        foreach ($attributes as $key => $value) {
            $accessor = $accessors[$key] ?? null;
            if ($accessor is nonnull) {
                $attributes[$key] =
                    $this->serializeAttributeAccessor($key, $accessor);
            } else if (C\contains_key($casts, $key)) {
                $attributes[$key] = $this->castAttribute($key, $value);
            }
        }
        foreach (
            $this->getArrayableItems($this->relationAggregateValues) as
                $alias => $aggregate
        )
            $attributes[$alias] = $aggregate['value'];
        foreach ($this->getArrayableAppends() as $key) {
            $accessor = $accessors[$key] ?? null;
            invariant(
                $accessor is nonnull,
                'No attribute accessor declared for %s',
                $key,
            );
            $attributes[$key] =
                $this->serializeAttributeAccessor($key, $accessor);
        }
        return $attributes;
    }

    protected function attributeAccessors(): dict<string, AttributeAccessor> {
        return dict[];
    }

    private function refreshAttributeCastCache(): void {
        $snapshot = shape(
            'owner' => \spl_object_hash($this) as string,
            'raw' => $this->getAttributes(),
        );
        if ($snapshot !== $this->attributeCastSnapshot) {
            $this->attributeCastCache = dict[];
            $this->attributeCastSnapshot = $snapshot;
        }
    }

    private function serializeAttributeAccessor(
        string $name,
        AttributeAccessor $accessor,
    ): mixed {
        if ($accessor is Attribute<_>) {
            return $this->mutateAttributeForArray(
                () ==> $this->mutateAttributeMarkedAttribute($name, $accessor),
            );
        }
        return $this->mutateAttributeForArray($accessor);
    }

    private function mutateAttributeMarkedAttribute(
        string $name,
        Attribute<mixed> $accessor,
    ): mixed {
        if (C\contains_key($this->attributeCastCache, $name)) {
            $cached = $this->attributeCastCache[$name];
            if (
                $accessor->withCaching ||
                ($accessor->withObjectCaching && \is_object($cached))
            )
                return $cached;
        }
        $value = $accessor->value();
        if (
            $accessor->withCaching ||
            ($accessor->withObjectCaching && \is_object($value))
        ) {
            $this->attributeCastCache[$name] = $value;
        } else {
            unset($this->attributeCastCache[$name]);
        }
        return $value;
    }

    protected function mutateAttributeForArray(
        (function(): mixed) $accessor,
    ): mixed {
        $value = $accessor();
        if ($value is \DateTimeInterface) return $this->serializeDate($value);
        return $value is Arrayable<_, _> ? $value->toArray() : $value;
    }

    protected function serializeDate(\DateTimeInterface $date): string {
        $utc = new \DateTimeImmutable('@'.(string)$date->getTimestamp());
        return ($utc->format('Y-m-d\\TH:i:s') as string).
            '.'.
            ($date->format('u') as string).
            'Z';
    }

    protected function initializeHasAttributes(): void {
        $class = nameof static;
        self::$declaredAppends[$class] ??= self::resolveDeclaredAppends();
        $this->mergeAppends(self::$declaredAppends[$class]);
    }

    private static function resolveDeclaredAppends(): vec<string> {
        $reflection = new \ReflectionClass(static::class);
        while ($reflection is \ReflectionClass) {
            $attribute = $reflection->getAttributeClass(Appends::class);
            if ($attribute is nonnull) return $attribute->columns;
            foreach ($reflection->getTraits() as $trait) {
                $attribute = $trait->getAttributeClass(Appends::class);
                if ($attribute is nonnull) return $attribute->columns;
            }
            $reflection = $reflection->getParentClass();
        }
        return vec[];
    }

    public function append(
        AppendSelection $attributes,
        string ...$more
    )[write_props]: this {
        return $this->mergeAppends(
            $attributes is string
                ? Vec\concat(vec[$attributes], $more)
                : $attributes,
        );
    }

    public readonly function getAppends()[]: vec<string> {
        return \HH\Readonly\as_mut($this->appends);
    }

    public function setAppends(vec<string> $appends)[write_props]: this {
        $this->appends = $appends;
        return $this;
    }

    public function mergeAppends(vec<string> $appends)[write_props]: this {
        if (C\is_empty($appends)) return $this;
        return $this->setAppends(
            vec(keyset(Vec\concat($this->appends, $appends))),
        );
    }

    public function hasAppended(string $attribute)[]: bool {
        return C\contains($this->getAppends(), $attribute);
    }

    public function withoutAppends()[write_props]: this {
        return $this->setAppends(vec[]);
    }

    protected function getArrayableAppends()[]: vec<string> {
        $names = dict[];
        foreach ($this->getAppends() as $name)
            $names[$name] = $name;
        return vec($this->getArrayableItems($names));
    }

    protected function getArrayableAttributes(
    )[]: dict<string, \Hacklar\Scalar> {
        return $this->getArrayableItems($this->getAttributes());
    }

    protected function getArrayableItems<TValue>(
        dict<string, TValue> $values,
    )[]: dict<string, TValue> {
        $visible = keyset($this->getVisible());
        $hidden = keyset($this->getHidden());
        $selected = dict[];
        foreach ($values as $key => $value) {
            if (
                (C\is_empty($visible) || C\contains($visible, $key)) &&
                !C\contains($hidden, $key)
            ) $selected[$key] = $value;
        }
        return $selected;
    }

    public function getDateFormat(): string {
        return 'Y-m-d H:i:s';
    }

    public function fromDateTime(TimestampValue $value): ?string {
        if ($value is null || $value === '' || $value === '0') return $value;
        $format = $this->getDateFormat();
        if ($value is \DateTimeInterface)
            return $value->format($format) as string;
        $date = \DateTimeImmutable::createFromFormat($format, $value);
        return (
            $date is \DateTimeImmutable ? $date : new \DateTimeImmutable($value)
        )
            ->format($format) as string;
    }

    public function setRawAttributes(
        \Hacklar\RawRow $attributes,
        bool $sync = false,
    )[write_props]: this {
        $raw = dict[];
        foreach ($attributes as $name => $value)
            $raw[$name] = \Hacklar\Value::scalar($value);
        $initialized = \HH\object_prop_array($this, true);
        $reset = keyset[];
        $decoded = dict[];
        foreach (static::PUBLIC_ATTRIBUTE_DEFAULTS as $name => $_) {
            if (C\contains_key($raw, $name)) {
                $decoded[$name] = $this->writePublicAttribute($name, $raw);
            } else if (C\contains_key($initialized, $name)) {
                // Hack cannot unset a property after initialization.
                $this->writePublicAttribute($name, dict[]);
                $reset[] = $name;
            }
        }
        $this->resetPublicAttributes = $reset;
        $this->decodedPublicAttributes = $decoded;
        $this->attributes = $raw;
        $this->relationAggregateValues = dict[];
        $this->attributeCastCache = dict[];
        $this->attributeCastSnapshot = null;
        $this->classCastCache = dict[];
        if ($sync) $this->syncOriginal();
        return $this;
    }

    public readonly function getRawOriginal()[]: dict<string, \Hacklar\Scalar> {
        return \HH\Readonly\as_mut($this->original);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent state API is available to callers. */
    public function syncOriginal()[write_props]: this {
        $this->original = $this->getAttributes();
        return $this;
    }

    protected function syncPersistedAttributes(
        dict<string, \Hacklar\Scalar> $attributes,
        bool $replace,
    ): void {
        if ($replace) $this->original = dict[];
        foreach ($attributes as $name => $value)
            $this->original[$name] = $value;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Public API for comparing an attribute with its persisted value. */
    public function originalIsEquivalent(string $key): bool {
        return $this->attributeMatchesOriginal(
            $key,
            $this->getAttributes()[$key] ?? null,
        );
    }

    private function attributeMatchesOriginal(
        string $key,
        \Hacklar\Scalar $attribute,
    ): bool {
        if (!C\contains_key($this->original, $key)) return false;
        $original = $this->original[$key];
        if ($attribute === $original) return true;
        if ($attribute is null || $original is null) return false;
        $cast = $this->getCasts()[$key] ?? null;
        if ($cast === 'float') {
            return Math\abs(
                (float)$this->castAttribute($key, $attribute) -
                    (float)$this->castAttribute($key, $original),
            ) <
                2.220446049250313e-16 * 4;
        }
        if (
            $cast is nonnull &&
            Str\starts_with($cast, 'encrypted') &&
            !C\is_empty(
                \Hacklar\EncryptionConfig::configured()->getPreviousKeys(),
            )
        ) return false;
        if ($cast is nonnull)
            return $this->castAttribute($key, $attribute) ===
                $this->castAttribute($key, $original);
        return \is_numeric($attribute) &&
            \is_numeric($original) &&
            (string)$attribute === (string)$original;
    }

    public function getDirty(): dict<string, \Hacklar\Scalar> {
        $dirty = dict[];
        foreach ($this->getAttributes() as $key => $value)
            if (!$this->attributeMatchesOriginal($key, $value))
                $dirty[$key] = $value;
        return $dirty;
    }

    public function isDirty(
        AttributeSelection $attributes = null,
        string ...$more
    ): bool {
        $selected = $attributes is vec<_>
            ? $attributes
            : ($attributes is string ? vec[$attributes] : vec[]);
        return
            $this->hasChanges($this->getDirty(), Vec\concat($selected, $more));
    }

    public function isClean(
        AttributeSelection $attributes = null,
        string ...$more
    ): bool {
        return !$this->isDirty($attributes, ...$more);
    }

    public readonly function getChanges()[]: dict<string, \Hacklar\Scalar> {
        return \HH\Readonly\as_mut($this->changes);
    }

    public readonly function getPrevious()[]: dict<string, \Hacklar\Scalar> {
        return \HH\Readonly\as_mut($this->previous);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent state API is available to callers. */
    public function syncChanges(): this {
        $this->syncWrittenChanges($this->getAttributes());
        return $this;
    }

    protected function syncWrittenChanges(
        dict<string, \Hacklar\Scalar> $written,
    ): void {
        $changes = dict[];
        $previous = dict[];
        foreach ($written as $key => $value) {
            if ($this->attributeMatchesOriginal($key, $value)) continue;
            $changes[$key] = $value;
            if (C\contains_key($this->original, $key))
                $previous[$key] = $this->original[$key];
        }
        $this->changes = $changes;
        $this->previous = $previous;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent state API is available to callers. */
    public function discardChanges()[write_props]: this {
        $this->setRawAttributes($this->original);
        $this->changes = dict[];
        $this->previous = dict[];
        return $this;
    }

    public function wasChanged(
        AttributeSelection $attributes = null,
        string ...$more
    )[]: bool {
        $selected = $attributes is vec<_>
            ? $attributes
            : ($attributes is string ? vec[$attributes] : vec[]);
        return $this->hasChanges($this->changes, Vec\concat($selected, $more));
    }

    protected function hasChanges(
        dict<string, \Hacklar\Scalar> $changes,
        vec<string> $attributes,
    )[]: bool {
        if (C\is_empty($attributes)) return !C\is_empty($changes);
        foreach ($attributes as $attribute)
            if (C\contains_key($changes, $attribute)) return true;
        return false;
    }
}
