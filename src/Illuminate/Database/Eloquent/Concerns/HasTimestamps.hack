namespace Illuminate\Database\Eloquent\Concerns;

case type TimestampValue = null | string | \DateTimeInterface;

trait HasTimestamps<TFields> {
    const ?string CREATED_AT = 'created_at';
    const ?string UPDATED_AT = 'updated_at';
    const bool TIMESTAMPS = true;

    public bool $exists = false;
    public bool $timestamps = true;

    abstract public function getTable(): string;
    abstract public function isDirty(
        AttributeSelection $attributes = null,
        string ...$more
    ): bool;
    abstract public function save(): Awaitable<bool>;
    abstract public static function withoutEvents<T>(
        (function(): T) $callback,
    ): T;
    abstract public function getDateFormat(): string;
    abstract public function fromDateTime(TimestampValue $value): ?string;
    abstract protected function column<T>(
        \HH\EnumClass\Label<TFields, \Hacklar\Column<T>> $key,
    ): \Hacklar\Column<T>;
    abstract protected function setRawAttribute(
        string $name,
        \HackCompat\Scalar $value,
    )[write_props]: void;

    public function initializeHasTimestamps()[write_props]: void {
        if ($this->timestamps) {
            $this->timestamps = static::TIMESTAMPS;
        }
    }

    // Laravel's touch($attribute): a given column is set to the current
    // time and saved; without one the model's timestamps are refreshed.
    public async function touch<T>(
        ?\HH\EnumClass\Label<TFields, \Hacklar\Column<T>> $attribute = null,
    ): Awaitable<bool> {
        if ($attribute is nonnull) {
            $this->setRawAttribute(
                $this->column($attribute)->name(),
                $this->fromDateTime($this->freshTimestamp()),
            );
            return await $this->save();
        }
        if (!$this->usesTimestamps()) return false;
        return await $this->updateTimestamps()->save();
    }

    public function touchQuietly<T>(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?\HH\EnumClass\Label<TFields, \Hacklar\Column<T>> $attribute = null,
    ): Awaitable<bool> {
        return static::withoutEvents(() ==> $this->touch($attribute));
    }

    public function updateTimestamps(): this {
        $time = $this->freshTimestamp();
        $updated = $this->getUpdatedAtColumn();
        if ($updated is nonnull && !$this->isDirty($updated))
            $this->setUpdatedAt($time);
        $created = $this->getCreatedAtColumn();
        if (!$this->exists && $created is nonnull && !$this->isDirty($created))
            $this->setCreatedAt($time);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Timestamp setters support fluent calls. */
    public function setCreatedAt(TimestampValue $value): this {
        $column = $this->getCreatedAtColumn();
        if ($column is nonnull)
            $this->setRawAttribute($column, $this->fromDateTime($value));
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Timestamp setters support fluent calls. */
    public function setUpdatedAt(TimestampValue $value): this {
        $column = $this->getUpdatedAtColumn();
        if ($column is nonnull)
            $this->setRawAttribute($column, $this->fromDateTime($value));
        return $this;
    }

    public function freshTimestamp(): \DateTimeImmutable {
        return new \DateTimeImmutable('now');
    }

    public function freshTimestampString(): string {
        return $this->freshTimestamp()->format($this->getDateFormat())
            as string;
    }

    public function usesTimestamps(): bool {
        return $this->timestamps && !static::isIgnoringTimestamps();
    }

    public function getCreatedAtColumn(): ?string {
        return static::CREATED_AT;
    }

    public function getUpdatedAtColumn(): ?string {
        return static::UPDATED_AT;
    }

    public function getQualifiedCreatedAtColumn(): ?string {
        $column = $this->getCreatedAtColumn();
        return $column is null ? null : $this->getTable().'.'.$column;
    }

    public function getQualifiedUpdatedAtColumn(): ?string {
        $column = $this->getUpdatedAtColumn();
        return $column is null ? null : $this->getTable().'.'.$column;
    }

    public static function withoutTimestamps<T>(
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        return static::withoutTimestampsOn(vec[static::class], $callback);
    }

    public static function withoutTimestampsOn<T>(
        vec<string> $models,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        return \Hacklar\TimestampContext::without($models, $callback);
    }

    public static function isIgnoringTimestamps(?string $class = null): bool {
        return \Hacklar\TimestampContext::ignores($class ?? static::class);
    }
}
