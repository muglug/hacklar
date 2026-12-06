namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\C;

// Framework mutators preserve object identity; application snapshots use clone.
<<\Hakana\Immutable>>
abstract class Model<TFields, TInsert, TUpdate> {
  use \Illuminate\Database\Eloquent\Concerns\HasAttributes<TFields>;

  public bool $exists = false;
  public bool $wasRecentlyCreated = false;

  public function __construct(protected \Lara\Executor $connection) {}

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
    $model->previous = dict[];
    $model->exists = true;
    $model->wasRecentlyCreated = false;
    $model = $model->setRawAttributes($attributes, true);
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
        if (!C\is_empty($this->getDirtyForUpdate())) {
          await $this->performUpdate();
          $this->syncChanges();
          await $this->fireModelEvent('updated', false);
        }
      }
    } else {
      if (!await $this->fireModelEvent('creating')) return false;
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
