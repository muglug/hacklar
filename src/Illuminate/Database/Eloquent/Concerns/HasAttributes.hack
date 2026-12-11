namespace Illuminate\Database\Eloquent\Concerns;

use namespace HH\Lib\{C, Dict, Keyset, Math, Regex, Str, Vec};
use type HH\EnumClass\Label;
use type Illuminate\Contracts\Database\Eloquent\{
    CastsAttributes,
    ComparesCastableAttributes,
};
use type Illuminate\Contracts\Support\Arrayable;
use type Illuminate\Database\Eloquent\Attributes\{AppendSelection, Appends};
use type Illuminate\Database\Eloquent\Casts\Attribute;
use type Hacklar\{NamedColumn};
use type HackCompat\{Scalar};

case type AttributeSelection = null | string | vec<string>;
case type AttributeAccessor = (function(): mixed) | Attribute<mixed>;
newtype AttributeSetter<TFields> =
    (Label<TFields, NamedColumn>, string, (function(mixed): Scalar));
newtype CastColumns<TFields, TStored> = shape(
    'names' => keyset<string>,
    'read' => (function(dict<string, Scalar>): TStored),
    'write' => (function(TStored)[]: dict<string, Scalar>),
);
type ClassCastEntry = shape(
    'owner' => string,
    'stored' => dict<string, Scalar>,
    'cast' => nonnull,
    'value' => nonnull,
    'write' => (function()[]: dict<string, Scalar>),
    // Laravel's isClassComparable: whether the current and original
    // attributes hold equal values, for casts that compare them.
    ?'compare' => (function(dict<string, Scalar>, dict<string, Scalar>): bool),
);

trait HasAttributes<TFields> {
    private static dict<string, vec<string>> $declaredAppends = dict[];
    protected vec<string> $appends = vec[];
    private dict<string, \HackCompat\Scalar> $attributes = dict[];
    protected \Hacklar\RelationAggregateValues $relationAggregateValues =
        dict[];
    private dict<string, \HackCompat\Scalar> $original = dict[];
    private ?string $dateFormat = null;
    private dict<string, \HackCompat\Scalar> $changes = dict[];
    private dict<string, \HackCompat\Scalar> $previous = dict[];
    private dict<string, \HackCompat\Scalar> $decodedPublicAttributes = dict[];
    private keyset<string> $resetPublicAttributes = keyset[];
    private dict<string, mixed> $attributeCastCache = dict[];
    private dict<string, ClassCastEntry> $classCastCache = dict[];
    private dict<string, string> $attributeCasts = dict[];
    private ?shape(
        'owner' => string,
        'raw' => dict<string, \HackCompat\Scalar>,
    ) $attributeCastSnapshot = null;

    const dict<string, \HackCompat\Scalar> PUBLIC_ATTRIBUTE_DEFAULTS = dict[];
    public static bool $snakeAttributes = true;
    private static ?\Illuminate\Encryption\Encrypter $encrypter = null;

    // Laravel's encryptUsing: the encrypter for encrypted columns, or null
    // for the configured one. Generated encrypted columns also rotate keys,
    // which needs the concrete Encrypter rather than the contract.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function encryptUsing(
        ?\Illuminate\Encryption\Encrypter $encrypter,
    ): void {
        self::$encrypter = $encrypter;
    }

    // The encrypter set with encryptUsing(), or one from APP_KEY, where
    // Laravel falls back to the Crypt facade.
    public static function currentEncrypter(
    ): \Illuminate\Encryption\Encrypter {
        return self::$encrypter ?? \Hacklar\EncryptionConfig::configured();
    }

    abstract protected function column<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): \Hacklar\Column<T>;
    abstract public function getHidden()[]: vec<string>;
    abstract public function usesTimestamps(): bool;
    abstract public function getCreatedAtColumn(): ?string;
    abstract public function getUpdatedAtColumn(): ?string;
    abstract public function getVisible()[]: vec<string>;

    protected function writePublicAttribute(
        string $_name,
        \HackCompat\RawRow $_attributes,
    )[write_props]: \HackCompat\Scalar {
        return null;
    }

    public function getAttribute<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): T {
        $column = $this->column($key);
        $name = $column->name();
        if (
            C\any(
                $this->classCastCache,
                $entry ==> C\contains_key($entry['stored'], $name),
            )
        )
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
        if (!C\contains_key($this->attributes, $name)) {
            $this->throwMissingAttributeExceptionIfApplicable($name);
            // A missing attribute the violation handler reported reads as
            // null, as in Laravel.
            if ($this->missingAttributeIsReported())
                return $column->read(dict[$name => null]);
        }
        return $column->read($this->attributes);
    }

    // getAttribute without the missing-attribute check, as Laravel's
    // getAttributeValue skips relation lookups.
    public function getAttributeValue<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): T {
        return $this->column($key)->read($this->getAttributes());
    }

    // Hack-only: the attribute by name, decoded by its column when it is a
    // generated field, for code holding a model without its field type
    // (factories, through HackCompat\Database\EloquentModel).
    public function getAttributeByName(string $key): mixed {
        $attributes = $this->getAttributes();
        if (!C\contains_key($attributes, $key)) return null;
        if (C\contains_key(static::PUBLIC_ATTRIBUTE_DEFAULTS, $key))
            return $this->decodedPublicAttributes[$key] ?? $attributes[$key];
        return $attributes[$key];
    }

    protected function getAttributeFromArray(string $key): \HackCompat\Scalar {
        return $this->getAttributes()[$key] ?? null;
    }

    // The value the attribute had when the model was loaded or last synced.
    public function getOriginal<T>(Label<TFields, \Hacklar\Column<T>> $key): T {
        return $this->column($key)->read($this->original);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getOriginalWithoutRewindingModel<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
    ): T {
        return $this->getOriginal($key);
    }

    // The stored values of the named attributes, null when absent.
    public function only(
        string ...$attributes
    ): dict<string, \HackCompat\Scalar> {
        $values = dict[];
        foreach ($attributes as $key) {
            $values[$key] = $this->getAttributeFromArray($key);
        }
        return $values;
    }

    public function except(
        string ...$attributes
    ): dict<string, \HackCompat\Scalar> {
        return Dict\filter_keys(
            $this->getAttributes(),
            $key ==> !C\contains($attributes, $key),
        );
    }

    abstract protected function throwMissingAttributeExceptionIfApplicable(
        string $key,
    ): void;

    abstract protected function missingAttributeIsReported(): bool;

    public function setAttribute<T>(
        Label<TFields, \Hacklar\Column<T>> $key,
        T $value,
    ): this {
        $column = $this->column($key);
        foreach ($this->attributeSetters() as list($field, $_, $setter)) {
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
        return tuple(
            $key,
            $column->name(),
            $value ==> $column->write($setter($value as TValue)),
        );
    }

    protected function getClassCastableAttributeValue<
        TStored as Scalar,
        <<__Enforceable>> reify TValue as nonnull,
    >(
        Label<TFields, \Hacklar\Column<TStored>> $key,
        CastsAttributes<TStored, TValue> $caster,
    ): TValue {
        return $this->getClassCastableAttributeValues<TStored, TValue>(
            $this->castColumn($key),
            $caster,
        );
    }

    protected function setClassCastableAttribute<
        TStored as Scalar,
        TValue as nonnull,
    >(
        Label<TFields, \Hacklar\Column<TStored>> $key,
        CastsAttributes<TStored, TValue> $caster,
        TValue $value,
    ): this {
        return $this->setClassCastableAttributes(
            $this->castColumn($key),
            $caster,
            $value,
        );
    }

    protected function castColumn<TStored as Scalar>(
        Label<TFields, \Hacklar\Column<TStored>> $key,
    ): CastColumns<TFields, TStored> {
        $column = $this->column($key);
        invariant(
            !$column->hasCustomEncoder(),
            'Value casts require a scalar storage column',
        );
        $name = $column->name();
        return shape(
            'names' => keyset[$name],
            'read' => (dict<string, Scalar> $attributes) ==>
                $column->read($attributes),
            'write' => (TStored $value)[] ==> dict[$name => $value],
        );
    }

    protected function pairCastColumns<TFirst, TSecond>(
        CastColumns<TFields, TFirst> $first,
        CastColumns<TFields, TSecond> $second,
    ): CastColumns<TFields, (TFirst, TSecond)> {
        $names = Keyset\union($first['names'], $second['names']);
        invariant(
            C\count($names) ===
                C\count($first['names']) + C\count($second['names']),
            'A value cast cannot bind a column twice',
        );
        return shape(
            'names' => $names,
            'read' => (dict<string, Scalar> $raw) ==>
                tuple(($first['read'])($raw), ($second['read'])($raw)),
            'write' => ((TFirst, TSecond) $values)[] ==> Dict\merge(
                ($first['write'])($values[0]),
                ($second['write'])($values[1]),
            ),
        );
    }

    protected function getClassCastableAttributeValues<
        TStored,
        <<__Enforceable>> reify TValue as nonnull,
    >(
        CastColumns<TFields, TStored> $columns,
        CastsAttributes<TStored, TValue> $caster,
    ): TValue {
        $raw = $this->getUncastAttributes();
        $stored = Dict\select_keys($raw, $columns['names']);
        $owner = \spl_object_hash($this) as string;
        $key = $this->classCastKey($columns['names'], $owner);
        $cached = $this->classCastCache[$key] ?? null;
        if (
            $cached is nonnull &&
            $cached['owner'] === $owner &&
            $cached['stored'] === $stored &&
            $cached['cast'] === $caster
        ) return $cached['value'] as TValue;

        $value = $caster->get(
            (
                $columns['read']
            )($this->mergeAttributesFromClassCasts($raw, $owner)),
        );
        $this->classCastCache[$key] =
            self::classCastEntry($owner, $stored, $columns, $caster, $value);
        return $value;
    }

    protected function setClassCastableAttributes<TStored, TValue as nonnull>(
        CastColumns<TFields, TStored> $columns,
        CastsAttributes<TStored, TValue> $caster,
        TValue $value,
    ): this {
        $owner = \spl_object_hash($this) as string;
        $key = $this->classCastKey($columns['names'], $owner);
        $stored = ($columns['write'])($caster->set($value));
        foreach ($stored as $name => $field)
            $this->writeRawAttribute($name, $field);
        $this->classCastCache[$key] =
            self::classCastEntry($owner, $stored, $columns, $caster, $value);
        return $this;
    }

    private function classCastKey(
        keyset<string> $names,
        string $owner,
    ): string {
        $key = Str\join($names, "\0");
        foreach ($this->classCastCache as $existing => $entry) {
            if ($existing === $key || $entry['owner'] !== $owner) continue;
            invariant(
                !C\any(
                    $names,
                    $name ==> C\contains_key($entry['stored'], $name),
                ),
                'Value casts cannot share a backing column',
            );
        }
        return $key;
    }

    private static function classCastEntry<TStored, TValue as nonnull>(
        string $owner,
        dict<string, Scalar> $stored,
        CastColumns<TFields, TStored> $columns,
        CastsAttributes<TStored, TValue> $caster,
        TValue $value,
    ): ClassCastEntry {
        $entry = shape(
            'owner' => $owner,
            'stored' => $stored,
            'cast' => $caster,
            'value' => $value,
            'write' => ()[] ==> ($columns['write'])($caster->set($value)),
        );
        if ($caster is ComparesCastableAttributes) {
            $entry['compare'] = (
                dict<string, Scalar> $current,
                dict<string, Scalar> $original,
            ) ==> {
                return $caster->compare(
                    $caster->get(($columns['read'])($current)),
                    $caster->get(($columns['read'])($original)),
                );
            };
        }
        return $entry;
    }

    protected function setRawAttribute(
        string $name,
        \HackCompat\Scalar $value,
    )[write_props]: void {
        foreach ($this->classCastCache as $key => $entry) {
            if (!C\contains_key($entry['stored'], $name)) continue;
            if (
                C\count($entry['stored']) > 1 &&
                $entry['owner'] === (\spl_object_hash($this) as string)
            ) {
                // Preserve pending writes on the other backing columns before replacing this one.
                $raw = $this->getUncastAttributes();
                foreach (
                    self::pendingClassCastValues($entry, $raw) as
                        $column => $field
                ) {
                    if ($column !== $name && $field !== $raw[$column])
                        $this->writeRawAttribute($column, $field);
                }
            }
            unset($this->classCastCache[$key]);
        }
        $this->writeRawAttribute($name, $value);
    }

    private function writeRawAttribute(
        string $name,
        Scalar $value,
    )[write_props]: void {
        if (C\contains_key(static::PUBLIC_ATTRIBUTE_DEFAULTS, $name))
            $this->decodedPublicAttributes[$name] =
                $this->writePublicAttribute($name, dict[$name => $value]);
        $this->attributes[$name] = $value;
        unset($this->resetPublicAttributes[$name]);
        unset($this->attributeCastCache[$name]);
    }

    public function getAttributes()[]: dict<string, \HackCompat\Scalar> {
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
            foreach ($attributes as $name => $value) {
                if ($value !== ($uncast[$name] ?? null))
                    $this->writeRawAttribute($name, $value);
            }
        }
        $this->classCastCache = dict[];
        $this->attributeCastCache = dict[];
        $this->attributeCastSnapshot = null;
    }

    protected function mergeAttributesFromClassCasts(
        dict<string, Scalar> $attributes,
        ?string $owner,
    )[]: dict<string, Scalar> {
        foreach ($this->classCastCache as $entry) {
            if ($owner is nonnull && $entry['owner'] !== $owner) continue;
            foreach (
                self::pendingClassCastValues($entry, $attributes) as
                    $name => $value
            )
                $attributes[$name] = $value;
        }
        return $attributes;
    }

    private static function pendingClassCastValues(
        ClassCastEntry $entry,
        dict<string, Scalar> $attributes,
    )[]: dict<string, Scalar> {
        $eligible = Dict\filter_with_key(
            $entry['stored'],
            ($name, $stored)[] ==> C\contains_key($attributes, $name) &&
                $stored === $attributes[$name],
        );
        return C\is_empty($eligible)
            ? dict[]
            : Dict\select_keys(($entry['write'])(), Vec\keys($eligible));
    }

    private function getUncastAttributes()[]: dict<string, \HackCompat\Scalar> {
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
        $attributes = $this->getArrayableAttributes();
        $accessors = $this->attributeAccessors();
        if (C\any($accessors, $accessor ==> $accessor is Attribute<_>))
            $this->refreshAttributeCastCache();
        $mutated = Vec\keys($accessors);
        $attributes = $this->addMutatedAttributesToArray($attributes, $mutated);
        $attributes = $this->addCastAttributesToArray($attributes, $mutated);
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

    public function getCasts(): dict<string, string> {
        $schema = $this->schemaCasts();
        $encrypted =
            Dict\filter($schema, $cast ==> Str\starts_with($cast, 'encrypted'));
        return Dict\merge(
            $schema,
            $this->casts(),
            $this->attributeCasts,
            $encrypted,
        );
    }

    protected function schemaCasts(): dict<string, string> {
        return dict[];
    }

    protected function casts(): dict<string, string> {
        return dict[];
    }

    public function mergeCasts(dict<string, string> $casts)[write_props]: this {
        $this->attributeCasts = Dict\merge($this->attributeCasts, $casts);
        return $this;
    }

    public function hasCast(
        string $key,
        AttributeSelection $types = null,
    ): bool {
        if (!C\contains_key($this->getCasts(), $key)) return false;
        if ($types is null || $types === vec[]) return true;
        $type = $this->getCastType($key);
        return $types is string ? $type === $types : C\contains($types, $type);
    }

    protected function getCastType(string $key): string {
        $cast = Str\trim($this->getCasts()[$key] ?? '');
        $parts = Str\split($cast, ':', 2);
        $type = Str\lowercase($parts[0]);
        if (!C\contains_key($parts, 1)) return $type;
        switch ($type) {
            case 'date':
            case 'datetime':
                return 'custom_datetime';
            case 'immutable_date':
            case 'immutable_datetime':
                return 'immutable_custom_datetime';
            case 'decimal':
                return 'decimal';
            default:
                return Str\lowercase($cast);
        }
    }

    protected function castAttribute(string $key, mixed $value): mixed {
        if ($value is null) return null;
        $type = $this->getCastType($key);
        if (Str\starts_with($type, 'encrypted'))
            return $this->castEncryptedAttribute($key, $value);
        switch ($type) {
            case 'int':
            case 'integer':
                return (int)$value;
            case 'real':
            case 'float':
            case 'double':
                return $this->fromFloat($value);
            case 'decimal':
                return $this->asDecimal($value, $this->decimalScale($key));
            case 'string':
                return (string)$value;
            case 'bool':
            case 'boolean':
                return self::toBoolean($value);
            case 'object':
                return $this->fromJson($value as string, true);
            case 'array':
            case 'json':
            case 'json:unicode':
                return $this->fromJson($value as string);
            case 'collection':
                $decoded = $this->fromJson($value as string);
                return new \Illuminate\Support\Collection(
                    $decoded is KeyedContainer<_, _> ? $decoded : dict[],
                );
            case 'date':
            case 'immutable_date':
                return $this->asDate($value);
            case 'datetime':
            case 'immutable_datetime':
            case 'custom_datetime':
            case 'immutable_custom_datetime':
                return $this->asDateTime($value);
            case 'timestamp':
                return $this->asTimestamp($value);
            default:
                return $value;
        }
    }

    protected function castEncryptedAttribute(
        string $key,
        mixed $_value,
    ): mixed {
        throw new \InvalidArgumentException(
            'No encrypted column declared for '.$key,
        );
    }

    private function serializeCastAttribute(
        string $key,
        mixed $value,
        string $cast,
    ): mixed {
        $result = $this->castAttribute($key, $value);
        if ($result is \DateTimeInterface) {
            $format = Str\split(Str\trim($cast), ':', 2)[1] ?? null;
            return $format is null
                ? $this->serializeDate($result)
                : $result->format($format) as string;
        }
        return $result is Arrayable<_, _> ? $result->toArray() : $result;
    }

    public function fromFloat(mixed $value): float {
        if ($value === 'Infinity') return \INF;
        if ($value === '-Infinity') return -\INF;
        if ($value === 'NaN') return \NAN;
        return (float)$value;
    }

    private static function toBoolean(mixed $value): bool {
        if ($value is bool) return $value;
        if ($value is int) return $value !== 0;
        if ($value is float) return $value !== 0.0;
        if ($value is string) return $value !== '' && $value !== '0';
        if ($value is Container<_>) return !C\is_empty($value);
        return $value is nonnull;
    }

    public function fromJson(?string $value, bool $asObject = false): mixed {
        if ($value is null || $value === '') return null;
        return \json_decode($value, !$asObject, 512, \JSON_FB_HACK_ARRAYS);
    }

    protected function asDate(mixed $value): \DateTimeImmutable {
        return $this->asDateTime($value)->modify('00:00:00.000000');
    }

    protected function asDateTime(mixed $value): \DateTimeImmutable {
        if ($value is \DateTimeImmutable) return $value;
        if ($value is \DateTime)
            return \DateTimeImmutable::createFromMutable($value)
                as \DateTimeImmutable;
        if (\is_numeric($value)) {
            return (new \DateTimeImmutable('@'.$this->asDecimal($value, 6)))
                ->setTimezone(new \DateTimeZone(\date_default_timezone_get()));
        }
        $date = $value as string;
        if (Regex\matches($date, re'/^[0-9]{4}-[0-9]{1,2}-[0-9]{1,2}$/D'))
            return (new \DateTimeImmutable($date))->setTime(0, 0);
        $parsed =
            \DateTimeImmutable::createFromFormat($this->getDateFormat(), $date);
        return $parsed is \DateTimeImmutable
            ? $parsed
            : new \DateTimeImmutable($date);
    }

    private function decimalScale(string $key): int {
        $scale = Str\split($this->getCasts()[$key], ':', 2)[1] ?? '';
        invariant(
            Regex\matches($scale, re'/^[0-9]+$/D'),
            'Invalid decimal cast scale',
        );
        return (int)$scale;
    }

    protected function asDecimal(mixed $value, int $decimals): string {
        $match = Regex\first_match(
            (string)$value,
            re'/^([+-]?)([0-9]+(?:\.[0-9]*)?|\.[0-9]+)((?:[Ee][+-]?[0-9]+)?)$/D',
        );
        // As Laravel's asDecimal(), an invalid or out-of-range value throws
        // MathException.
        if ($match is null)
            throw new \Illuminate\Support\Exceptions\MathException(
                'Unable to cast value to a decimal.',
            );
        $exponent = (int)Str\trim_left($match[3], 'Ee');
        if ($exponent < -1000 || $exponent > 1000)
            throw new \Illuminate\Support\Exceptions\MathException(
                'Unable to cast value to a decimal.',
            );
        $parts = Str\split($match[2], '.', 2);
        $point = Str\length($parts[0]) + $exponent;
        $digits = $parts[0].($parts[1] ?? '');
        if ($point < 1) {
            $digits = Str\repeat('0', 1 - $point).$digits;
            $point = 1;
        }
        $cut = $point + $decimals;
        $length = Str\length($digits);
        $fixed = $cut < $length
            ? Str\slice($digits, 0, $cut)
            : $digits.Str\repeat('0', $cut - $length);
        if ($cut < $length && (int)$digits[$cut] >= 5)
            $fixed = self::incrementDecimalDigits($fixed);

        $wholeLength = Str\length($fixed) - $decimals;
        $whole = Str\trim_left(Str\slice($fixed, 0, $wholeLength), '0');
        $sign =
            $match[1] === '-' && Str\trim_left($fixed, '0') !== '' ? '-' : '';
        $integer = $sign.($whole === '' ? '0' : $whole);
        return $decimals === 0
            ? $integer
            : $integer.'.'.Str\slice($fixed, $wholeLength);
    }

    private static function incrementDecimalDigits(string $digits): string {
        $length = Str\length($digits);
        $position = $length;
        while ($position > 0 && $digits[$position - 1] === '9')
            $position--;
        if ($position === 0) return '1'.Str\repeat('0', $length);
        return Str\slice($digits, 0, $position - 1).
            (string)((int)$digits[$position - 1] + 1).
            Str\repeat('0', $length - $position);
    }

    protected function attributeAccessors(): dict<string, AttributeAccessor> {
        return dict[];
    }

    const vec<string> PRIMITIVE_CAST_TYPES = vec[
        'array',
        'bool',
        'boolean',
        'collection',
        'custom_datetime',
        'date',
        'datetime',
        'decimal',
        'double',
        'encrypted',
        'encrypted:array',
        'encrypted:collection',
        'encrypted:json',
        'encrypted:object',
        'float',
        'hashed',
        'immutable_date',
        'immutable_datetime',
        'immutable_custom_datetime',
        'int',
        'integer',
        'json',
        'json:unicode',
        'object',
        'real',
        'string',
        'timestamp',
    ];

    // Laravel's addDateAttributesToArray: the date attributes serialized
    // with serializeDate().
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function addDateAttributesToArray(
        dict<string, mixed> $attributes,
    ): dict<string, mixed> {
        foreach ($this->getDates() as $key) {
            if ($key is null) continue;
            $value = $attributes[$key] ?? null;
            if ($value is null) continue;
            $attributes[$key] = $this->serializeDate($this->asDateTime($value));
        }
        return $attributes;
    }

    // Laravel's addMutatedAttributesToArray: each present accessor-backed
    // attribute replaced by its serialized accessor value.
    protected function addMutatedAttributesToArray(
        dict<string, mixed> $attributes,
        vec<string> $mutatedAttributes,
    ): dict<string, mixed> {
        $accessors = $this->attributeAccessors();
        foreach ($mutatedAttributes as $key) {
            $accessor = $accessors[$key] ?? null;
            if ($accessor is null || !C\contains_key($attributes, $key))
                continue;
            $attributes[$key] =
                $this->serializeAttributeAccessor($key, $accessor);
        }
        return $attributes;
    }

    // Laravel's addCastAttributesToArray: each present cast attribute that
    // has no accessor, cast and serialized.
    protected function addCastAttributesToArray(
        dict<string, mixed> $attributes,
        vec<string> $mutatedAttributes,
    ): dict<string, mixed> {
        foreach ($this->getCasts() as $key => $cast) {
            if (
                !C\contains_key($attributes, $key) ||
                C\contains($mutatedAttributes, $key)
            )
                continue;
            $attributes[$key] =
                $this->serializeCastAttribute($key, $attributes[$key], $cast);
        }
        return $attributes;
    }

    private static dict<string, vec<string>> $mutatorCache = dict[];
    private static dict<string, vec<string>> $attributeMutatorCache = dict[];

    // Laravel's cacheMutatedAttributes. Laravel finds get*Attribute methods
    // and Attribute-returning methods by reflection on a class; here the
    // accessors are the typed attributeAccessors() table, an instance
    // method, so this caches the table's names for this model's class.
    public function cacheMutatedAttributes(): void {
        $accessors = $this->attributeAccessors();
        self::$mutatorCache[nameof static] = Vec\keys(
            Dict\filter($accessors, $accessor ==> !($accessor is Attribute<_>)),
        );
        self::$attributeMutatorCache[nameof static] = Vec\keys(
            Dict\filter($accessors, $accessor ==> $accessor is Attribute<_>),
        );
    }

    // The accessor-function names cached for the class, as Laravel's
    // get*Attribute mutator methods.
    protected static function getMutatorMethods(string $class): vec<string> {
        return self::$mutatorCache[$class] ?? vec[];
    }

    // The Attribute accessor names cached for the class.
    protected static function getAttributeMarkedMutatorMethods(
        string $class,
    ): vec<string> {
        return self::$attributeMutatorCache[$class] ?? vec[];
    }

    public function getMutatedAttributes(): vec<string> {
        if (!C\contains_key(self::$mutatorCache, nameof static))
            $this->cacheMutatedAttributes();
        return Vec\concat(
            static::getMutatorMethods(nameof static),
            static::getAttributeMarkedMutatorMethods(nameof static),
        );
    }

    // Whether the attribute has a plain accessor function, Laravel's
    // get{Key}Attribute.
    public function hasGetMutator(string $key): bool {
        $accessor = $this->attributeAccessors()[$key] ?? null;
        return $accessor is nonnull && !($accessor is Attribute<_>);
    }

    public function hasAttributeMutator(string $key): bool {
        return ($this->attributeAccessors()[$key] ?? null) is Attribute<_>;
    }

    // Hack Attributes always carry a getter.
    public function hasAttributeGetMutator(string $key): bool {
        return $this->hasAttributeMutator($key);
    }

    public function hasAnyGetMutator(string $key): bool {
        return C\contains_key($this->attributeAccessors(), $key);
    }

    // Whether attributeSetters() declares a setter for the attribute,
    // Laravel's set{Key}Attribute.
    public function hasSetMutator(string $key): bool {
        return
            C\any($this->attributeSetters(), $setter ==> $setter[1] === $key);
    }

    // Hack Attributes are read-only accessors; setters are declared with
    // attributeSetters(), which hasSetMutator() reports.
    public function hasAttributeSetMutator(string $key): bool {
        return false;
    }

    // Laravel's mutateAttribute: the plain accessor's value. Hack accessors
    // read the model themselves, so the raw value is not passed in.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function mutateAttribute(string $key, mixed $value): mixed {
        $accessor = $this->attributeAccessors()[$key] ?? null;
        if ($accessor is null || $accessor is Attribute<_>)
            throw new \LogicException('No get mutator declared for '.$key);
        return $accessor();
    }

    // Laravel's transformModelValue: an accessor's value, else the cast
    // value, else a date for date attributes, else the value itself.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function transformModelValue(string $key, mixed $value): mixed {
        $accessor = $this->attributeAccessors()[$key] ?? null;
        if ($accessor is Attribute<_>)
            return $this->mutateAttributeMarkedAttribute($key, $accessor);
        if ($accessor is nonnull) return $accessor();
        if ($this->hasCast($key)) return $this->castAttribute($key, $value);
        if ($value is nonnull && C\contains($this->getDates(), $key))
            return $this->asDateTime($value);
        return $value;
    }

    // Laravel's setMutatedAttributeValue: writes the value through the
    // attribute's declared setter.
    protected function setMutatedAttributeValue(
        string $key,
        mixed $value,
    ): this {
        foreach ($this->attributeSetters() as list($_, $name, $setter)) {
            if ($name !== $key) continue;
            $this->setRawAttribute($name, $setter($value));
            return $this;
        }
        throw new \LogicException('No set mutator declared for '.$key);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function setAttributeMarkedMutatedAttributeValue(
        string $key,
        mixed $value,
    ): this {
        return $this->setMutatedAttributeValue($key, $value);
    }

    // Laravel's fillJsonAttribute: sets "column->path" inside the column's
    // JSON document.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function fillJsonAttribute(string $key, mixed $value): this {
        $parts = Str\split($key, '->', 2);
        invariant(
            C\count($parts) === 2,
            'JSON attribute keys are column->path',
        );
        $column = $parts[0];
        $this->mergeAttributeFromCachedCasts($column);
        $json = $this->castAttributeAsJson(
            $column,
            $this->getArrayAttributeWithValue($parts[1], $column, $value),
        );
        $this->setRawAttribute(
            $column,
            $this->isEncryptedCastable($column)
                ? $this->castAttributeAsEncryptedString($column, $json)
                : $json,
        );
        return $this;
    }

    protected function getArrayAttributeWithValue(
        string $path,
        string $key,
        mixed $value,
    ): dict<arraykey, mixed> {
        return self::withJsonPath(
            $this->getArrayAttributeByKey($key),
            Str\split($path, '->'),
            $value,
        );
    }

    private static function withJsonPath(
        dict<arraykey, mixed> $array,
        vec<string> $segments,
        mixed $value,
    ): dict<arraykey, mixed> {
        $segment = $segments[0];
        if (C\count($segments) === 1) {
            $array[$segment] = $value;
            return $array;
        }
        $child = $array[$segment] ?? null;
        $array[$segment] = self::withJsonPath(
            $child is KeyedContainer<_, _> ? self::jsonDict($child) : dict[],
            Vec\drop($segments, 1),
            $value,
        );
        return $array;
    }

    private static function jsonDict(
        KeyedContainer<arraykey, mixed> $value,
    ): dict<arraykey, mixed> {
        $array = dict[];
        foreach ($value as $key => $item)
            $array[$key] = $item;
        return $array;
    }

    // The column's JSON document as an array, decrypting encrypted columns.
    protected function getArrayAttributeByKey(
        string $key,
    ): dict<arraykey, mixed> {
        $raw = $this->getAttributes()[$key] ?? null;
        if ($raw is null) return dict[];
        $json = $this->isEncryptedCastable($key)
            ? $this->fromEncryptedString((string)$raw)
            : (string)$raw;
        $decoded = $this->fromJson($json);
        return $decoded is KeyedContainer<_, _>
            ? self::jsonDict($decoded)
            : dict[];
    }

    // Laravel's mergeAttributesFromCachedCasts: writes the pending values of
    // cached value casts back to the raw attributes.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function mergeAttributesFromCachedCasts(): void {
        $uncast = $this->getUncastAttributes();
        $merged = $this->mergeAttributesFromClassCasts(
            $uncast,
            \spl_object_hash($this) as string,
        );
        foreach ($merged as $name => $value) {
            if ($value !== ($uncast[$name] ?? null))
                $this->writeRawAttribute($name, $value);
        }
        $this->mergeAttributesFromAttributeCasts();
    }

    protected function mergeAttributeFromCachedCasts(string $key): void {
        $this->mergeAttributeFromClassCasts($key);
        $this->mergeAttributeFromAttributeCasts($key);
    }

    protected function mergeAttributeFromClassCasts(string $key): void {
        $uncast = $this->getUncastAttributes();
        $merged = $this->mergeAttributesFromClassCasts(
            $uncast,
            \spl_object_hash($this) as string,
        );
        if (
            C\contains_key($merged, $key) &&
            $merged[$key] !== ($uncast[$key] ?? null)
        )
            $this->writeRawAttribute($key, $merged[$key]);
    }

    // Hack Attribute accessors have no setter, so attribute casts hold no
    // pending writes.
    protected function mergeAttributesFromAttributeCasts(): void {}

    protected function mergeAttributeFromAttributeCasts(string $key): void {}

    // Laravel's ensureCastsAreStringValues: casts given as a vec join their
    // arguments after a colon, and Stringish cast objects become strings.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function ensureCastsAreStringValues(
        dict<string, mixed> $casts,
    ): dict<string, string> {
        return Dict\map_with_key($casts, ($attribute, $cast) ==> {
            if ($cast is string) return $cast;
            if ($cast is Traversable<_>) {
                $parts = Vec\map($cast, $part ==> $part as string);
                return C\count($parts) === 1
                    ? $parts[0]
                    : $parts[0].':'.Str\join(Vec\drop($parts, 1), ',');
            }
            if ($cast is \StringishObject) return $cast->__toString();
            throw new \InvalidArgumentException(
                'The cast object for the '.
                $attribute.
                ' attribute must implement Stringable.',
            );
        });
    }

    // The cast's class name without its ":arguments".
    protected function parseCasterClass(string $class): string {
        return Str\split($class, ':', 2)[0];
    }

    // Laravel's isClassCastable: whether the cast names a class rather than
    // a primitive cast type. Hack value casts are bound with castColumn();
    // this reads the cast strings from getCasts().
    protected function isClassCastable(string $key): bool {
        $cast = $this->getCasts()[$key] ?? null;
        if ($cast is null) return false;
        $class = $this->parseCasterClass($cast);
        if (C\contains(static::PRIMITIVE_CAST_TYPES, $class)) return false;
        if (
            \class_exists($class) ||
            \interface_exists($class) ||
            \enum_exists($class)
        )
            return true;
        throw new \Illuminate\Database\Eloquent\InvalidCastException(
            $this,
            $key,
            $class,
        );
    }

    protected function isEnumCastable(string $key): bool {
        $cast = $this->getCasts()[$key] ?? null;
        if ($cast is null) return false;
        $class = $this->parseCasterClass($cast);
        return !C\contains(static::PRIMITIVE_CAST_TYPES, $class) &&
            \enum_exists($class);
    }

    private function castClassIs(string $key, string $interface): bool {
        if ($this->isEnumCastable($key) || !$this->isClassCastable($key))
            return false;
        $implemented =
            \class_implements($this->parseCasterClass($this->getCasts()[$key]));
        return $implemented is KeyedContainer<_, _> &&
            C\contains_key($implemented, $interface);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isClassComparable(string $key): bool {
        return $this->castClassIs(
            $key,
            nameof \Illuminate\Contracts\Database\Eloquent\ComparesCastableAttributes,
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isClassDeviable(string $key): bool {
        return $this->castClassIs(
            $key,
            nameof \Illuminate\Contracts\Database\Eloquent\DeviatesCastableAttributes,
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isClassSerializable(string $key): bool {
        return $this->castClassIs(
            $key,
            nameof \Illuminate\Contracts\Database\Eloquent\SerializesCastableAttributes,
        );
    }

    // Laravel's AsEncryptedArrayObject and AsEncryptedCollection casts,
    // matched by name.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isEncryptedClassCastable(string $key): bool {
        if (!$this->isClassCastable($key)) return false;
        $cast = $this->getCasts()[$key];
        return Str\starts_with(
            $cast,
            'Illuminate\\Database\\Eloquent\\Casts\\AsEncryptedArrayObject',
        ) ||
            Str\starts_with(
                $cast,
                'Illuminate\\Database\\Eloquent\\Casts\\AsEncryptedCollection',
            );
    }

    // Applies the "hashed" casts before a save. Laravel hashes in
    // setAttribute(); public property writes cannot be intercepted here,
    // so the new or changed values are hashed when the model is saved.
    protected function hashCastAttributes(bool $dirtyOnly): void {
        $uncast = $this->getUncastAttributes();
        foreach ($this->getCasts() as $key => $cast) {
            if ($cast !== 'hashed') continue;
            if ($dirtyOnly && !$this->isDirty($key)) continue;
            $value = $uncast[$key] ?? null;
            if (!$value is string) continue;
            $hashed = $this->castAttributeAsHashedString($key, $value);
            if ($hashed !== $value) $this->writeRawAttribute($key, $hashed);
        }
    }

    // Laravel's "hashed" cast: hashes a plain value and checks that an
    // already hashed one matches the hasher's configuration.
    protected function castAttributeAsHashedString(
        string $key,
        ?string $value,
    ): ?string {
        if ($value is null) return null;
        $hasher = \Illuminate\Support\Facades\Hash::getFacadeRoot();
        if (!$hasher->isHashed($value)) return $hasher->make($value);
        if (!$hasher->verifyConfiguration($value))
            throw new \RuntimeException(
                "Could not verify the hashed value's configuration.",
            );
        return $value;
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

    protected function mutateAttributeMarkedAttribute(
        string $key,
        Attribute<mixed> $accessor,
    ): mixed {
        if (C\contains_key($this->attributeCastCache, $key)) {
            $cached = $this->attributeCastCache[$key];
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
            $this->attributeCastCache[$key] = $value;
        } else {
            unset($this->attributeCastCache[$key]);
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
    )[]: dict<string, \HackCompat\Scalar> {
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
        return $this->dateFormat ?? 'Y-m-d H:i:s';
    }

    public function setDateFormat(string $format): this {
        $this->dateFormat = $format;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isJsonCastable(string $key): bool {
        return $this->hasCast($key, vec[
            'array',
            'json',
            'json:unicode',
            'object',
            'collection',
            'encrypted:array',
            'encrypted:collection',
            'encrypted:json',
            'encrypted:object',
        ]);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isEncryptedCastable(string $key): bool {
        return $this->hasCast($key, vec[
            'encrypted',
            'encrypted:array',
            'encrypted:collection',
            'encrypted:json',
            'encrypted:object',
        ]);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isDecimalCast(string $cast): bool {
        return Str\starts_with($cast, 'decimal:');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isCustomDateTimeCast(string $cast): bool {
        return Str\starts_with($cast, 'date:') ||
            Str\starts_with($cast, 'datetime:');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isImmutableCustomDateTimeCast(string $cast): bool {
        return Str\starts_with($cast, 'immutable_date:') ||
            Str\starts_with($cast, 'immutable_datetime:');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isDateCastableWithCustomFormat(string $key): bool {
        return $this->hasCast(
            $key,
            vec['custom_datetime', 'immutable_custom_datetime'],
        );
    }

    // Whether the value is a Y-m-d date without a time.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isStandardDateFormat(string $value): bool {
        return Regex\matches($value, re"/^(\d{4})-(\d{1,2})-(\d{1,2})$/");
    }

    // The timestamp columns, which Laravel treats as dates.
    public function getDates(): vec<?string> {
        if (!$this->usesTimestamps()) return vec[];
        return vec[$this->getCreatedAtColumn(), $this->getUpdatedAtColumn()];
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isDateAttribute(string $key): bool {
        return
            C\contains($this->getDates(), $key) || $this->isDateCastable($key);
    }

    protected function getJsonCastFlags(string $key): int {
        return $this->hasCast($key, vec['json:unicode'])
            ? \JSON_UNESCAPED_UNICODE
            : 0;
    }

    protected function asJson(mixed $value, int $flags = 0): string {
        $error = null;
        $json = \json_encode_with_error($value, inout $error, $flags);
        if (!($json is string) || $error is nonnull)
            throw new \Illuminate\Database\Eloquent\JsonEncodingException(
                $error[1] ?? 'Malformed value',
            );
        return $json;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function castAttributeAsJson(string $key, mixed $value): string {
        try {
            return $this->asJson($value, $this->getJsonCastFlags($key));
        } catch (\Illuminate\Database\Eloquent\JsonEncodingException $e) {
            throw
                \Illuminate\Database\Eloquent\JsonEncodingException::forAttribute(
                    nameof static,
                    $key,
                    $e->getMessage(),
                );
        }
    }

    protected function asTimestamp(mixed $value): int {
        return $this->asDateTime($value)->getTimestamp();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function castAttributeAsEncryptedString(
        string $key,
        string $value,
    ): string {
        return static::currentEncrypter()->encrypt($value, false);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function fromEncryptedString(string $value): string {
        return static::currentEncrypter()->decrypt($value, false) as string;
    }

    // The attributes an update writes, as Laravel's hook for subclasses.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getDirtyForUpdate(): dict<string, \HackCompat\Scalar> {
        return $this->getDirty();
    }

    // The attributes an insert writes, as Laravel's hook for subclasses.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getAttributesForInsert(
    )[]: dict<string, \HackCompat\Scalar> {
        return $this->getAttributes();
    }

    protected function isDateCastable(string $key): bool {
        return $this->hasCast(
            $key,
            vec[
                'date',
                'datetime',
                'immutable_date',
                'immutable_datetime',
                'custom_datetime',
                'immutable_custom_datetime',
            ],
        );
    }

    public function hasAttribute(string $key): bool {
        return C\contains_key($this->getAttributes(), $key) ||
            C\contains_key($this->getCasts(), $key);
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
        \HackCompat\RawRow $attributes,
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

    public readonly function getRawOriginal(
    )[]: dict<string, \HackCompat\Scalar> {
        return \HH\Readonly\as_mut($this->original);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent state API is available to callers. */
    public function syncOriginal()[write_props]: this {
        $this->original = $this->getAttributes();
        return $this;
    }

    public function syncOriginalAttribute(
        string $attribute,
    )[write_props]: this {
        return $this->syncOriginalAttributes(vec[$attribute]);
    }

    public function syncOriginalAttributes(
        vec<string> $attributes,
    )[write_props]: this {
        $current = $this->getAttributes();
        foreach ($attributes as $name) {
            if (C\contains_key($current, $name)) {
                $this->original[$name] = $current[$name];
            } else {
                unset($this->original[$name]);
            }
        }
        return $this;
    }

    protected function syncPersistedAttributes(
        dict<string, \HackCompat\Scalar> $attributes,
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
        \HackCompat\Scalar $attribute,
    ): bool {
        if (!C\contains_key($this->original, $key)) return false;
        $original = $this->original[$key];
        if ($attribute === $original) return true;
        foreach ($this->classCastCache as $entry) {
            $compare = Shapes::idx($entry, 'compare');
            if ($compare is nonnull && C\contains_key($entry['stored'], $key))
                return $compare($this->getAttributes(), $this->original);
        }
        if ($attribute is null || $original is null) return false;
        $cast = $this->getCasts()[$key] ?? null;
        if (
            $cast is nonnull &&
            C\contains(keyset['real', 'float', 'double'], Str\lowercase($cast))
        ) {
            return Math\abs(
                (float)$this->castAttribute($key, $attribute) -
                    (float)$this->castAttribute($key, $original),
            ) <
                2.220446049250313e-16 * 4;
        }
        if (
            $cast is nonnull &&
            Str\starts_with($cast, 'encrypted') &&
            !C\is_empty(static::currentEncrypter()->getPreviousKeys())
        ) return false;
        if ($cast is nonnull) {
            $current = $this->castAttribute($key, $attribute);
            $previous = $this->castAttribute($key, $original);
            if (
                $current is \DateTimeInterface &&
                $previous is \DateTimeInterface
            )
                return $this->serializeDate($current) ===
                    $this->serializeDate($previous);
            return $current === $previous;
        }
        return \is_numeric($attribute) &&
            \is_numeric($original) &&
            (string)$attribute === (string)$original;
    }

    public function getDirty(): dict<string, \HackCompat\Scalar> {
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

    public readonly function getChanges()[]: dict<string, \HackCompat\Scalar> {
        return \HH\Readonly\as_mut($this->changes);
    }

    public readonly function getPrevious()[]: dict<string, \HackCompat\Scalar> {
        return \HH\Readonly\as_mut($this->previous);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent state API is available to callers. */
    public function syncChanges(): this {
        $this->syncWrittenChanges($this->getAttributes());
        return $this;
    }

    protected function syncWrittenChanges(
        dict<string, \HackCompat\Scalar> $written,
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
        dict<string, \HackCompat\Scalar> $changes,
        ?vec<string> $attributes = null,
    )[]: bool {
        if ($attributes is null || C\is_empty($attributes))
            return !C\is_empty($changes);
        foreach ($attributes as $attribute)
            if (C\contains_key($changes, $attribute)) return true;
        return false;
    }
}
