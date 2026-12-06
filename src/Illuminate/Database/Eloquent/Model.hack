namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\C;
use type HH\EnumClass\Label;

// Attribute access is explicit so typed writes always pass through dirty tracking.
abstract class Model<TFields, TInsert, TUpdate> {
  private dict<string, \Lara\Scalar> $attributes = dict[];
  private dict<string, \Lara\Scalar> $original = dict[];
  private dict<string, \Lara\Scalar> $changes = dict[];
  public bool $exists = false;
  public bool $wasRecentlyCreated = false;

  public function __construct(protected \Lara\Executor $connection) {}

  abstract protected function column<T>(
    Label<TFields, \Lara\Column<T>> $key,
  ): \Lara\Column<T>;
  abstract public function getCasts(): dict<string, \Lara\NamedColumn>;
  abstract public function fill(TUpdate $attributes): this;
  abstract protected function performInsert(): Awaitable<void>;
  abstract protected function performUpdate(): Awaitable<void>;
  abstract protected function performDeleteOnModel(): Awaitable<void>;
  abstract public function fresh(): Awaitable<?this>;

  public function getConnection(): \Lara\Executor {
    return $this->connection;
  }

  public async function newFromBuilder(
    \Lara\RawRow $attributes,
  ): Awaitable<this> {
    $model = clone $this;
    $model->changes = dict[];
    $model->exists = true;
    $model->wasRecentlyCreated = false;
    $model = $model->setRawAttributes($attributes, true);
    await $model->fireModelEvent('retrieved', false);
    return $model;
  }

  public function getAttribute<T>(Label<TFields, \Lara\Column<T>> $key): T {
    return $this->column($key)->read($this->attributes);
  }

  public function setAttribute<T>(
    Label<TFields, \Lara\Column<T>> $key,
    T $value,
  ): this {
    $column = $this->column($key);
    $this->attributes[$column->name()] = $column->write($value);
    return $this;
  }

  public function getAttributes(): dict<string, \Lara\Scalar> {
    return $this->attributes;
  }

  public function setRawAttributes(
    \Lara\RawRow $attributes,
    bool $sync = false,
  ): this {
    $this->attributes = dict[];
    foreach ($attributes as $name => $value)
      $this->attributes[$name] = \Lara\Value::scalar($value);
    if ($sync) $this->syncOriginal();
    return $this;
  }

  public function getRawOriginal(): dict<string, \Lara\Scalar> {
    return $this->original;
  }

  /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent state API is available to callers. */
  public function syncOriginal(): this {
    $this->original = $this->attributes;
    return $this;
  }

  protected function originalIsEquivalent(string $key): bool {
    if (!C\contains_key($this->original, $key)) return false;
    if ($this->attributes[$key] === $this->original[$key]) return true;
    $cast = $this->getCasts()[$key] ?? null;
    return $cast is nonnull &&
      $cast->readUntyped($this->attributes) ===
        $cast->readUntyped($this->original);
  }

  public function getDirty(): dict<string, \Lara\Scalar> {
    $dirty = dict[];
    foreach ($this->attributes as $key => $value)
      if (!$this->originalIsEquivalent($key)) $dirty[$key] = $value;
    return $dirty;
  }

  public function isDirty(?vec<string> $attributes = null): bool {
    $dirty = $this->getDirty();
    return $attributes is null
      ? !C\is_empty($dirty)
      : C\any($attributes, $key ==> C\contains_key($dirty, $key));
  }

  public function isClean(?vec<string> $attributes = null): bool {
    return !$this->isDirty($attributes);
  }

  public function getChanges(): dict<string, \Lara\Scalar> {
    return $this->changes;
  }

  public function wasChanged(?vec<string> $attributes = null): bool {
    return $attributes is null
      ? !C\is_empty($this->changes)
      : C\any($attributes, $key ==> C\contains_key($this->changes, $key));
  }

  // The event integration can be overridden without exposing mutable attributes.
  protected async function fireModelEvent(
    string $_event,
    bool $_halt = true,
  ): Awaitable<bool> {
    return true;
  }

  public async function save(): Awaitable<bool> {
    if (!await $this->fireModelEvent('saving')) return false;
    if ($this->exists) {
      if ($this->isDirty()) {
        if (!await $this->fireModelEvent('updating')) return false;
        await $this->performUpdate();
        $this->changes = $this->getDirty();
        await $this->fireModelEvent('updated', false);
      }
    } else {
      if (!await $this->fireModelEvent('creating')) return false;
      await $this->performInsert();
      $this->exists = true;
      $this->wasRecentlyCreated = true;
      await $this->fireModelEvent('created', false);
    }
    await $this->fireModelEvent('saved', false);
    $this->syncOriginal();
    return true;
  }

  public function update(TUpdate $attributes): Awaitable<bool> {
    if (!$this->exists)
      return async {
        return false;
      };
    return $this->fill($attributes)->save();
  }

  public async function delete(): Awaitable<?bool> {
    if (!$this->exists) return null;
    if (!await $this->fireModelEvent('deleting')) return false;
    await $this->performDeleteOnModel();
    $this->exists = false;
    await $this->fireModelEvent('deleted', false);
    return true;
  }

  public async function refresh(): Awaitable<this> {
    if (!$this->exists) return $this;
    $fresh = await $this->fresh();
    if ($fresh is null)
      throw new \OutOfBoundsException('Model record does not exist');
    $this->setRawAttributes($fresh->getAttributes(), true);
    return $this;
  }
}
