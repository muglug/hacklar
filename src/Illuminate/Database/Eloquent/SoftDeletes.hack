namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\C;
use type Illuminate\Database\Eloquent\Concerns\ModelEventListener;

trait SoftDeletes<TFields, TInsert, TUpdate, TModel, TRelations>
    implements \HackCompat\Database\Restorable {
    require extends Model<TFields, TInsert, TUpdate, TModel, TRelations>;

    abstract const string DELETED_AT;
    protected bool $forceDeleting = false;

    abstract protected static function newSoftDeletingScope(
    ): SoftDeletingScope<TFields, TModel, TRelations>;
    abstract protected function setKeysForSaveQuery(): \Hacklar\Sql;
    abstract public function newModelQuery(
    ): Builder<TFields, TModel, TRelations>;

    <<__NeedsConcrete>>
    public static function bootSoftDeletes(): void {
        if (!static::hasGlobalScope(nameof SoftDeletingScope))
            static::addGlobalScope(static::newSoftDeletingScope());
    }

    // Laravel's initializeSoftDeletes: the deleted-at column casts to a
    // datetime unless the model casts it already.
    public function initializeSoftDeletes(): void {
        $column = $this->getDeletedAtColumn();
        if (!C\contains_key($this->getCasts(), $column))
            $this->mergeCasts(dict[$column => 'datetime']);
    }

    <<__Override>>
    protected function initializeTraits(): void {
        parent::initializeTraits();
        $this->initializeSoftDeletes();
    }

    // The scopes Laravel's SoftDeletingScope adds as static calls, such as
    // Posts::withTrashed(); generated models return their typed query on
    // the class's resolved connection.
    <<__NeedsConcrete>>
    abstract public static function withTrashed(
        bool $withTrashed = true,
    ): Builder<TFields, TModel, TRelations>;

    <<__NeedsConcrete>>
    abstract public static function withoutTrashed(
    ): Builder<TFields, TModel, TRelations>;

    <<__NeedsConcrete>>
    abstract public static function onlyTrashed(
    ): Builder<TFields, TModel, TRelations>;

    // The class's query including trashed models, as the generated row
    // shapes' interface.
    <<__NeedsConcrete>>
    abstract protected static function forwardedTrashedRows(
    ): \HackCompat\Database\RowWrites<
        TFields,
        TModel,
        TRelations,
        TInsert,
        TUpdate,
    >;

    // Laravel's restoreOrCreate macro as a static call: the first model
    // matching the attributes, trashed or not, restored; or a new one.
    <<__NeedsConcrete>>
    public static async function restoreOrCreate(
        TInsert $attributes,
        ?TUpdate $values = null,
    ): Awaitable<TModel> where TModel as \HackCompat\Database\Restorable {
        $instance = await static::forwardedTrashedRows()
            ->firstOrCreate($attributes, $values);
        await $instance->restore();
        return $instance;
    }

    // Laravel's createOrRestore macro as a static call: a new model, or the
    // existing one that conflicts with it, restored.
    <<__NeedsConcrete>>
    public static async function createOrRestore(
        TInsert $attributes,
    ): Awaitable<TModel> where TModel as \HackCompat\Database\Restorable {
        $instance =
            await static::forwardedTrashedRows()->createOrFirst($attributes);
        await $instance->restore();
        return $instance;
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

    public static function isSoftDeletable(): bool {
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
