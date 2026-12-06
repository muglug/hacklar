namespace Illuminate\Database\Eloquent\Concerns;

use namespace HH\Lib\{C, Math, Str, Vec};
use type HH\EnumClass\Label;

case type AttributeSelection = null | string | vec<string>;

<<\Hakana\Immutable>>
trait HasAttributes<TFields> {
  private dict<string, \Lara\Scalar> $attributes = dict[];
  private dict<string, \Lara\Scalar> $original = dict[];
  private dict<string, \Lara\Scalar> $changes = dict[];
  private dict<string, \Lara\Scalar> $previous = dict[];

  abstract protected function column<T>(
    Label<TFields, \Lara\Column<T>> $key,
  ): \Lara\Column<T>;
  abstract public function getCasts(): dict<string, string>;
  abstract protected function castAttribute(string $key, mixed $value): mixed;

  public function getAttribute<T>(Label<TFields, \Lara\Column<T>> $key): T {
    return $this->column($key)->read($this->attributes);
  }

  public function setAttribute<T>(
    Label<TFields, \Lara\Column<T>> $key,
    T $value,
  ): this {
    $column = $this->column($key);
    $this->setRawAttribute($column->name(), $column->write($value));
    return $this;
  }

  protected function setRawAttribute(
    string $name,
    \Lara\Scalar $value,
  )[write_props]: void {
    /* HAKANA_IGNORE[ImmutablePropertyWrite] Explicit Laravel mutators update the shared model in place. */
    $this->attributes[$name] = $value;
  }

  public function getAttributes(): dict<string, \Lara\Scalar> {
    return $this->attributes;
  }

  public function getDateFormat(): string {
    return 'Y-m-d H:i:s';
  }

  public function fromDateTime(TimestampValue $value): ?string {
    if ($value is null || $value === '' || $value === '0') return $value;
    $format = $this->getDateFormat();
    if ($value is \DateTimeInterface) return $value->format($format) as string;
    $date = \DateTimeImmutable::createFromFormat($format, $value);
    return
      ($date is \DateTimeImmutable ? $date : new \DateTimeImmutable($value))
        ->format($format) as string;
  }

  public function setRawAttributes(
    \Lara\RawRow $attributes,
    bool $sync = false,
  )[write_props]: this {
    $raw = dict[];
    foreach ($attributes as $name => $value)
      $raw[$name] = \Lara\Value::scalar($value);
    /* HAKANA_IGNORE[ImmutablePropertyWrite] Hydration and refresh retain the shared model's identity. */
    $this->attributes = $raw;
    if ($sync) $this->syncOriginal();
    return $this;
  }

  public readonly function getRawOriginal()[]: dict<string, \Lara\Scalar> {
    return \HH\Readonly\as_mut($this->original);
  }

  /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent state API is available to callers. */
  public function syncOriginal()[write_props]: this {
    /* HAKANA_IGNORE[ImmutablePropertyWrite] Snapshot bookkeeping follows in-place Laravel mutations. */
    $this->original = $this->attributes;
    return $this;
  }

  public function originalIsEquivalent(string $key): bool {
    if (!C\contains_key($this->original, $key)) return false;
    $attribute = $this->attributes[$key] ?? null;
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
        \Illuminate\Encryption\Encrypter::configured()->getPreviousKeys(),
      )
    ) return false;
    if ($cast is nonnull)
      return $this->castAttribute($key, $attribute) ===
        $this->castAttribute($key, $original);
    return \is_numeric($attribute) &&
      \is_numeric($original) &&
      (string)$attribute === (string)$original;
  }

  public function getDirty(): dict<string, \Lara\Scalar> {
    $dirty = dict[];
    foreach ($this->attributes as $key => $value)
      if (!$this->originalIsEquivalent($key)) $dirty[$key] = $value;
    return $dirty;
  }

  protected function getDirtyForUpdate(): dict<string, \Lara\Scalar> {
    return $this->getDirty();
  }

  public function isDirty(
    AttributeSelection $attributes = null,
    string ...$more
  ): bool {
    $selected = $attributes is vec<_>
      ? $attributes
      : ($attributes is string ? vec[$attributes] : vec[]);
    return $this->hasChanges($this->getDirty(), Vec\concat($selected, $more));
  }

  public function isClean(
    AttributeSelection $attributes = null,
    string ...$more
  ): bool {
    return !$this->isDirty($attributes, ...$more);
  }

  public readonly function getChanges()[]: dict<string, \Lara\Scalar> {
    return \HH\Readonly\as_mut($this->changes);
  }

  public readonly function getPrevious()[]: dict<string, \Lara\Scalar> {
    return \HH\Readonly\as_mut($this->previous);
  }

  /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent state API is available to callers. */
  public function syncChanges(): this {
    $changes = $this->getDirty();
    $previous = dict[];
    foreach ($changes as $key => $_)
      if (C\contains_key($this->original, $key))
        $previous[$key] = $this->original[$key];
    /* HAKANA_IGNORE[ImmutablePropertyWrite] Saved change history belongs to the shared model. */
    $this->changes = $changes;
    /* HAKANA_IGNORE[ImmutablePropertyWrite] Saved change history belongs to the shared model. */
    $this->previous = $previous;
    return $this;
  }

  /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent state API is available to callers. */
  public function discardChanges()[write_props]: this {
    /* HAKANA_IGNORE[ImmutablePropertyWrite] Laravel discardChanges restores this model in place. */
    $this->attributes = $this->original;
    /* HAKANA_IGNORE[ImmutablePropertyWrite] Laravel discardChanges clears this model's history. */
    $this->changes = dict[];
    /* HAKANA_IGNORE[ImmutablePropertyWrite] Laravel discardChanges clears this model's history. */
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
    dict<string, \Lara\Scalar> $changes,
    vec<string> $attributes,
  )[]: bool {
    if (C\is_empty($attributes)) return !C\is_empty($changes);
    foreach ($attributes as $attribute)
      if (C\contains_key($changes, $attribute)) return true;
    return false;
  }
}
