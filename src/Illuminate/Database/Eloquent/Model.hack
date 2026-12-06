namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Str, Vec};

// Framework mutators preserve object identity; application snapshots use clone.
<<__ConsistentConstruct, \Hakana\Immutable>>
abstract class Model<TFields, TInsert, TUpdate, TModel> {
  use \Illuminate\Database\Eloquent\Concerns\GuardsAttributes;
  use \Illuminate\Database\Eloquent\Concerns\HasAttributes<TFields>;
  use \Illuminate\Database\Eloquent\Concerns\HasGlobalScopes<TFields, TModel>;
  use \Illuminate\Database\Eloquent\Concerns\HasTimestamps;

  protected static bool $modelsShouldPreventSilentlyDiscardingAttributes =
    false;
  protected static ?(function(
    nonnull,
    vec<string>,
    MassAssignmentException,
  ): void) $discardedAttributeViolationCallback = null;

  public bool $wasRecentlyCreated = false;
  protected int $perPage = 15;

  public function __construct(protected \Lara\Executor $connection) {
    $this->initializeHasTimestamps();
  }

  public function fill(TUpdate $_attributes): this {
    throw new \LogicException('Model does not support mass assignment');
  }

  public function forceFill(TUpdate $attributes): this {
    return static::unguarded(() ==> $this->fill($attributes));
  }

  public static function preventSilentlyDiscardingAttributes(
    bool $value = true,
  ): void {
    static::$modelsShouldPreventSilentlyDiscardingAttributes = $value;
  }

  public static function preventsSilentlyDiscardingAttributes(): bool {
    return static::$modelsShouldPreventSilentlyDiscardingAttributes;
  }

  public static function handleDiscardedAttributeViolationUsing(
    ?(function(nonnull, vec<string>, MassAssignmentException): void) $callback,
  ): void {
    static::$discardedAttributeViolationCallback = $callback;
  }

  protected function fillAttributes(
    dict<arraykey, mixed> $attributes,
    (function(string): void) $assign,
  ): void {
    $totallyGuarded = $this->totallyGuarded();
    $fillable = $this->fillableFromArray($attributes);
    foreach ($fillable as $name => $_) {
      $key = $name as string;
      if ($this->isFillable($key)) {
        $assign($key);
      } else if (
        $totallyGuarded || static::preventsSilentlyDiscardingAttributes()
      ) {
        $this->handleDiscardedAttributeViolation(
          vec[$key],
          'Add ['.
          $key.
          '] to fillable property to allow mass assignment on ['.
          \get_class($this).
          '].',
        );
      }
    }

    if (
      C\count($attributes) !== C\count($fillable) &&
      static::preventsSilentlyDiscardingAttributes()
    ) {
      $keys = Vec\map(
        Vec\diff(Vec\keys($attributes), Vec\keys($fillable)),
        $key ==> $key as string,
      );
      $this->handleDiscardedAttributeViolation(
        $keys,
        'Add fillable property ['.
        Str\join($keys, ', ').
        '] to allow mass assignment on ['.
        \get_class($this).
        '].',
      );
    }
  }

  private function handleDiscardedAttributeViolation(
    vec<string> $keys,
    string $message,
  ): void {
    $exception = new MassAssignmentException($message);
    $callback = static::$discardedAttributeViolationCallback;
    if ($callback is null) throw $exception;
    $callback($this, $keys, $exception);
  }

  protected async function performInsert(): Awaitable<void> {
    throw new \LogicException('Model does not support instance inserts');
  }

  protected async function performUpdate(): Awaitable<void> {
    throw new \LogicException('Model does not support instance updates');
  }

  protected async function performDeleteOnModel(): Awaitable<void> {
    throw new \LogicException('Model does not support instance deletion');
  }

  public async function fresh(): Awaitable<?this> {
    if (!$this->exists) return null;
    throw new \LogicException('Model does not have a primary key');
  }

  public function registerGlobalScopes<TBuilder as Builder<TFields, TModel>>(
    TBuilder $builder,
  ): TBuilder {
    foreach ($this->getGlobalScopes() as $identifier => $scope)
      $builder->withGlobalScope($identifier, $scope);
    return $builder;
  }

  public function getPerPage(): int {
    return $this->perPage;
  }

  public function setPerPage(int $perPage)[write_props]: this {
    /* HAKANA_IGNORE[ImmutablePropertyWrite] Laravel configures the query model in place. */
    $this->perPage = $perPage;
    return $this;
  }

  public function getConnection(): \Lara\Executor {
    return $this->connection;
  }

  public async function newFromBuilder(
    \Lara\RawRow $attributes,
  ): Awaitable<this> {
    $model = new static($this->connection);
    $model->exists = true;
    $model->setRawAttributes($attributes, true);
    await $model->fireModelEvent('retrieved', false);
    return $model;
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
        if ($this->usesTimestamps()) $this->updateTimestamps();
        if (!C\is_empty($this->getDirtyForUpdate())) {
          await $this->performUpdate();
          $this->syncChanges();
          await $this->fireModelEvent('updated', false);
        }
      }
    } else {
      if (!await $this->fireModelEvent('creating')) return false;
      if ($this->usesTimestamps()) $this->updateTimestamps();
      await $this->performInsert();
      /* HAKANA_IGNORE[ImmutablePropertyWrite] Laravel save updates the shared model in place. */
      $this->exists = true;
      /* HAKANA_IGNORE[ImmutablePropertyWrite] Laravel save updates the shared model in place. */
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
    /* HAKANA_IGNORE[ImmutablePropertyWrite] Laravel delete updates the shared model in place. */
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
