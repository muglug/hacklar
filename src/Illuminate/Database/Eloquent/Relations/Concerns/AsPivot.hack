namespace Illuminate\Database\Eloquent\Relations\Concerns;

use namespace HH\Lib\{C, Str};
use type Illuminate\Database\Eloquent\Model;
use type Hacklar\{Comparison, Sql};

/**
 * Laravel builds a pivot model from any attribute array and table name.
 * Pivot models here are the generated models of pivot tables, so the table
 * is fixed by the class and fromAttributes() checks that it matches.
 * Attributes are raw column values, as for the model's raw attributes.
 */
trait AsPivot<TFields, TInsert, TUpdate, TModel, TRelations> {
    require extends Model<TFields, TInsert, TUpdate, TModel, TRelations>;

    // The parent model of the relation that created the pivot.
    public mixed $pivotParent = null;
    // The related model of the relation that created the pivot.
    public mixed $pivotRelated = null;
    protected string $pivotForeignKey = '';
    protected string $pivotRelatedKey = '';

    <<__NeedsConcrete>>
    public static function fromAttributes(
        nonnull $parent,
        \HackCompat\RawRow $attributes,
        string $table,
        bool $exists = false,
    ): this {
        invariant(
            $parent is Model<_, _, _, _, _>,
            'A pivot parent must be an Eloquent model',
        );
        $instance = new static($parent->getConnection());
        invariant(
            $instance->getTable() === $table,
            'Pivot model %s does not use table %s',
            static::class,
            $table,
        );
        $instance->timestamps = $instance->hasTimestampAttributes($attributes);
        $instance->setRawAttributes($attributes, $exists);
        $instance->pivotParent = $parent;
        $instance->exists = $exists;
        return $instance;
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    <<__NeedsConcrete>>
    public static function fromRawAttributes(
        nonnull $parent,
        \HackCompat\RawRow $attributes,
        string $table,
        bool $exists = false,
    ): this {
        return static::fromAttributes($parent, $attributes, $table, $exists);
    }

    /**
     * Laravel's attach() and sync() fill a custom pivot with forceFill(),
     * so attribute values go through the pivot's casts. Attributes here are
     * stored raw, so this stores each value as its cast would: a JSON-cast
     * value is encoded, a date is formatted and a boolean becomes 0 or 1.
     */
    public function castAttributesForStorage(
        dict<string, mixed> $attributes,
    ): dict<string, \HackCompat\Scalar> {
        $stored = dict[];
        foreach ($attributes as $key => $value) {
            if ($this->isJsonCastable($key) && !($value is string)) {
                $stored[$key] = $this->castAttributeAsJson($key, $value);
            } else if ($value is \DateTimeInterface) {
                $stored[$key] = $this->fromDateTime($value);
            } else if ($value is bool) {
                $stored[$key] = $value ? 1 : 0;
            } else if (
                $value is null ||
                $value is int ||
                $value is float ||
                $value is string
            ) {
                $stored[$key] = $value;
            } else {
                throw new \InvalidArgumentException(
                    'Pivot attribute '.$key.' has no cast to store it',
                );
            }
        }
        return $stored;
    }

    // Deletes by the pivot keys when the pivot has no primary key.
    <<__Override>>
    public async function delete(): Awaitable<?bool> {
        if (
            !C\is_empty($this->getPersistenceKeyColumns()) ||
            $this->pivotForeignKey === '' ||
            $this->pivotRelatedKey === ''
        )
            return await parent::delete();
        if (!await $this->dispatchModelEvent('deleting')) return false;
        $result = await $this->getConnection()->execute(
            Sql::raw('DELETE FROM ')
                ->then(Sql::identifier($this->getTable()))
                ->then(Sql::raw(' WHERE '))
                ->then($this->getDeleteQuery()),
        );
        $this->exists = false;
        await $this->dispatchModelEvent('deleted', false);
        return $result['affected'] > 0;
    }

    // The predicate selecting this pivot row by its keys.
    protected function getDeleteQuery(): Sql {
        $attributes = $this->getRawOriginal();
        return Sql::allOf(vec[
            Sql::compare(
                $this->pivotForeignKey,
                Comparison::EQ,
                $attributes[$this->pivotForeignKey] ??
                    $this->getAttributes()[$this->pivotForeignKey] ??
                    null,
            ),
            Sql::compare(
                $this->pivotRelatedKey,
                Comparison::EQ,
                $attributes[$this->pivotRelatedKey] ??
                    $this->getAttributes()[$this->pivotRelatedKey] ??
                    null,
            ),
        ]);
    }

    <<__Override>>
    public function getForeignKey(): string {
        return $this->pivotForeignKey;
    }

    public function getRelatedKey(): string {
        return $this->pivotRelatedKey;
    }

    public function getOtherKey(): string {
        return $this->getRelatedKey();
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setPivotKeys(string $foreignKey, string $relatedKey): this {
        $this->pivotForeignKey = $foreignKey;
        $this->pivotRelatedKey = $relatedKey;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setRelatedModel(mixed $related = null): this {
        $this->pivotRelated = $related;
        return $this;
    }

    // Whether the attributes include the creation timestamp column.
    public function hasTimestampAttributes(
        ?\HackCompat\RawRow $attributes = null,
    ): bool {
        $column = $this->getCreatedAtColumn();
        return $column is nonnull &&
            C\contains_key($attributes ?? $this->getAttributes(), $column);
    }

    <<__Override>>
    public function getCreatedAtColumn(): ?string {
        $parent = $this->pivotParent;
        return $parent is Model<_, _, _, _, _>
            ? $parent->getCreatedAtColumn()
            : parent::getCreatedAtColumn();
    }

    <<__Override>>
    public function getUpdatedAtColumn(): ?string {
        $parent = $this->pivotParent;
        return $parent is Model<_, _, _, _, _>
            ? $parent->getUpdatedAtColumn()
            : parent::getUpdatedAtColumn();
    }

    // A single primary key, or the pivot keys and their values.
    public function getQueueableId(): mixed {
        if (C\count($this->getPersistenceKeyColumns()) === 1)
            return $this->getKey();
        $attributes = $this->getAttributes();
        return Str\format(
            '%s:%s:%s:%s',
            $this->pivotForeignKey,
            self::queueableKey($attributes[$this->pivotForeignKey] ?? null),
            $this->pivotRelatedKey,
            self::queueableKey($attributes[$this->pivotRelatedKey] ?? null),
        );
    }

    private static function queueableKey(\HackCompat\Scalar $value): string {
        if ($value is string) return $value;
        if ($value is int) return (string)$value;
        if ($value is float) return (string)$value;
        return '';
    }

    <<__Override>>
    public function unsetRelations(): this {
        $this->pivotParent = null;
        $this->pivotRelated = null;
        return parent::unsetRelations();
    }
}
