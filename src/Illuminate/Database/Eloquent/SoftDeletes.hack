namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\C;
use type Illuminate\Database\Eloquent\Concerns\ModelEventListener;

trait SoftDeletes<TFields, TInsert, TUpdate, TModel> {
    require extends Model<TFields, TInsert, TUpdate, TModel>;

    abstract const string DELETED_AT;
    protected bool $forceDeleting = false;

    abstract protected static function newSoftDeletingScope(
    ): SoftDeletingScope<TFields, TModel>;
    abstract protected function setKeysForSaveQuery(): \Hacklar\Sql;
    abstract public function newModelQuery(): Builder<TFields, TModel>;

    <<__NeedsConcrete>>
    public static function bootSoftDeletes(): void {
        if (!static::hasGlobalScope(nameof SoftDeletingScope))
            static::addGlobalScope(static::newSoftDeletingScope());
    }

    public function forceDeleteQuietly(): Awaitable<?bool> {
        return static::withoutEvents(() ==> $this->forceDelete());
    }

    public async function forceDelete(): Awaitable<?bool> {
        if (!await $this->dispatchModelEvent('forceDeleting')) return false;
        $this->forceDeleting = true;
        try {
            $deleted = await $this->delete();
        } finally {
            $this->forceDeleting = false;
        }
        if ($deleted === true)
            await $this->dispatchModelEvent('forceDeleted', false);
        return $deleted;
    }

    <<__Override>>
    protected function deletesPermanently(): bool {
        return $this->isForceDeleting();
    }

    <<__Override>>
    protected async function performDeleteOnModel(): Awaitable<void> {
        if ($this->isForceDeleting()) {
            await $this->newModelQuery()
                ->whereRaw($this->setKeysForSaveQuery())
                ->forceDelete();
            return;
        }
        await $this->runSoftDelete();
    }

    protected async function runSoftDelete(): Awaitable<void> {
        $columns = $this->softDeleteColumns();
        $stored = await $this->performUpdate($columns);
        if ($stored is null)
            throw new \OutOfBoundsException('Model record does not exist');
        foreach ($columns as $column => $_) {
            invariant(
                C\contains_key($stored, $column),
                'Stored row omitted %s',
                $column,
            );
            $value = \Hacklar\Value::scalar($stored[$column]);
            $this->setRawAttribute($column, $value);
            $columns[$column] = $value;
        }
        $this->syncPersistedAttributes($columns, false);
        await $this->dispatchModelEvent('trashed', false);
    }

    protected function softDeleteColumns(): dict<string, \HackCompat\Scalar> {
        $time = $this->freshTimestampString();
        $columns = dict[$this->getDeletedAtColumn() => $time];
        $updated = $this->getUpdatedAtColumn();
        if ($this->usesTimestamps() && $updated is nonnull)
            $columns[$updated] = $time;
        return $columns;
    }

    public function restoreQuietly(): Awaitable<bool> {
        return static::withoutEvents(() ==> $this->restore());
    }

    public async function restore(): Awaitable<bool> {
        if (!await $this->dispatchModelEvent('restoring')) return false;
        $column = $this->getDeletedAtColumn();
        $this->setRawAttribute($column, null);
        $this->exists = true;
        $restored = await $this->saveExisting(null, keyset[$column]);
        if ($restored) await $this->dispatchModelEvent('restored', false);
        return $restored;
    }

    public function isSoftDeletable(): bool {
        return true;
    }

    public function trashed(): bool {
        return ($this->getAttributes()[$this->getDeletedAtColumn()] ?? null)
            is nonnull;
    }

    <<__NeedsConcrete>>
    public static function softDeleted(
        ModelEventListener<TModel> $callback,
    ): void {
        static::registerModelEvent('trashed', $callback);
    }

    <<__NeedsConcrete>>
    public static function restoring(
        ModelEventListener<TModel> $callback,
    ): void {
        static::registerModelEvent('restoring', $callback);
    }

    <<__NeedsConcrete>>
    public static function restored(
        ModelEventListener<TModel> $callback,
    ): void {
        static::registerModelEvent('restored', $callback);
    }

    <<__NeedsConcrete>>
    public static function forceDeleting(
        ModelEventListener<TModel> $callback,
    ): void {
        static::registerModelEvent('forceDeleting', $callback);
    }

    <<__NeedsConcrete>>
    public static function forceDeleted(
        ModelEventListener<TModel> $callback,
    ): void {
        static::registerModelEvent('forceDeleted', $callback);
    }

    public function isForceDeleting(): bool {
        return $this->forceDeleting;
    }

    public function getDeletedAtColumn(): string {
        return static::DELETED_AT;
    }

    public function getQualifiedDeletedAtColumn(): string {
        return $this->getTable().'.'.$this->getDeletedAtColumn();
    }
}
