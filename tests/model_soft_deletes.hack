namespace Lara\Test;

use namespace App\Models;
use namespace Illuminate\Database\Eloquent;
use namespace Lara;

final class ObservedSoftDeleteRecord extends Models\SoftDeleteRecord {
    public vec<(string, bool, bool)> $events = vec[];
    public ?string $veto = null;
    public string $now = '2026-12-06 15:01:00';

    <<__Override>>
    public function freshTimestamp(): \DateTimeImmutable {
        return new \DateTimeImmutable($this->now);
    }

    <<__Override>>
    protected async function fireModelEvent(
        string $event,
        bool $halt = true,
    ): Awaitable<bool> {
        $this->events[] =
            tuple($event, $this->exists, $this->isForceDeleting());
        if ($halt && $this->veto === $event) return false;
        return await parent::fireModelEvent($event, $halt);
    }
}

<<__EntryPoint>>
async function model_soft_delete_tests(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::connect(
                ':memory:',
            )
    );
    $previousScopes = Models\SoftDeleteRecord::getAllGlobalScopes();
    try {
        await $db->execute(Lara\Sql::raw(
            'CREATE TEMPORARY TABLE soft_delete_records (id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL UNIQUE, archived_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        await model_soft_delete_lifecycle($db);
        await model_soft_delete_bulk($db);
        await model_soft_delete_creation($db);
        echo "Eloquent soft deletion, restoration, and force deletion passed\n";
    } finally {
        Models\SoftDeleteRecord::setAllGlobalScopes($previousScopes);
        await $db->close();
    }
}

async function model_soft_delete_lifecycle(Lara\Executor $db): Awaitable<void> {
    $model = new ObservedSoftDeleteRecord(
        $db,
        shape('id' => 1, 'name' => 'Visible'),
    );
    $saved = await $model->save();
    invariant(
        $saved &&
            !$model->trashed() &&
            $model->getQualifiedDeletedAtColumn() ===
                'soft_delete_records.archived_at' &&
            ($model->getCasts()['archived_at'] ?? null) === 'datetime' &&
            ObservedSoftDeleteRecord::hasGlobalScope(
                nameof Eloquent\SoftDeletingScope,
            ),
        'Opted-in construction registers the scope and defines its typed timestamp',
    );
    $alias = $model;
    $model->events = vec[];
    $model->now = '2026-12-06 15:02:00';
    $model->fillable(vec['name']);
    $model->name = 'Draft';
    $deleted = await $model->delete();
    $original = $model->getRawOriginal();
    invariant(
        $deleted === true &&
            $alias->exists &&
            $alias->trashed() &&
            $alias->archived_at === $model->now &&
            $alias->getAttribute(#archived_at) === $model->now &&
            $alias->updated_at === $model->now &&
            $alias->getAttribute(#updated_at) === $model->now &&
            ($original['archived_at'] ?? null) === $model->now &&
            !$alias->isDirty(vec['archived_at', 'updated_at']) &&
            $alias->isDirty('name') &&
            $model->events ===
                vec[
                    tuple('deleting', true, false),
                    tuple('trashed', true, false),
                    tuple('deleted', true, false),
                ],
        'Soft delete updates the shared model and its timestamp snapshot in event order',
    );
    $invisible = await Models\SoftDeleteRecord::find($db, 1);
    $all = await Models\SoftDeleteRecord::withTrashed($db)->count();
    $active = await Models\SoftDeleteRecord::withoutTrashed($db)->count();
    $activeViaFlag =
        await Models\SoftDeleteRecord::withTrashed($db, false)->count();
    $archived = await Models\SoftDeleteRecord::onlyTrashed($db)->findOrFail(1);
    invariant(
        $invisible is null &&
            $all === 1 &&
            $active === 0 &&
            $activeViaFlag === 0 &&
            $archived->getAttribute(#name) === 'Visible',
        'Reads exclude soft-deleted rows by default and allow either explicit selection',
    );
    $livePage = await Models\SoftDeleteRecord::query($db)->paginate(1);
    $trashedPage = await Models\SoftDeleteRecord::onlyTrashed($db)->paginate(1);
    invariant(
        $livePage->total() === 0 &&
            $livePage->items() === vec[] &&
            $trashedPage->total() === 1 &&
            \HH\Lib\C\first($trashedPage->items())?->getAttribute(#id) === 1,
        'Pagination counts and retrieves records under the same soft-delete scope',
    );
    $codec = Models\SoftDeleteRecord::jobModel()->required();
    $restoredReference = await $codec->hydrate($db, $codec->encode($model));
    invariant(
        $restoredReference->exists &&
            $restoredReference->trashed() &&
            $restoredReference->getAttribute(#name) === 'Visible',
        'Queue restoration resolves the archived record from its primary key',
    );
    $model->veto = 'restoring';
    $vetoed = await $model->restore();
    invariant(!$vetoed && $model->trashed(), 'Restoring may be vetoed');
    $model->veto = null;
    $model->events = vec[];
    $model->now = '2026-12-06 15:03:00';
    $restored = await $model->restore();
    $fresh = (await Models\SoftDeleteRecord::find($db, 1)) as nonnull;
    invariant(
        $restored &&
            $alias->exists &&
            !$alias->trashed() &&
            $fresh->name === 'Draft' &&
            $fresh->archived_at is null &&
            $alias->archived_at is null &&
            !$alias->isFillable('archived_at') &&
            $fresh->getAttribute(#updated_at) === $model->now &&
            $model->events ===
                vec[
                    tuple('restoring', true, false),
                    tuple('saving', true, false),
                    tuple('updating', true, false),
                    tuple('updated', true, false),
                    tuple('saved', true, false),
                    tuple('restored', true, false),
                ],
        'Restore clears the timestamp on the same model and saves ordinary dirty attributes',
    );
    await $model->delete();
    $model->veto = 'forceDeleting';
    $blocked = await $model->forceDelete();
    invariant(
        $blocked === false && !$model->isForceDeleting(),
        'Force deletion may be vetoed',
    );
    $model->veto = null;
    $model->events = vec[];
    $forced = await $model->forceDelete();
    $gone = await Models\SoftDeleteRecord::withTrashed($db)->find(1);
    invariant(
        $forced === true &&
            !$alias->exists &&
            $gone is null &&
            $model->events ===
                vec[
                    tuple('forceDeleting', true, false),
                    tuple('deleting', true, true),
                    tuple('deleted', false, true),
                    tuple('forceDeleted', false, false),
                ],
        'Force delete physically removes the row and exposes its state through model events',
    );
}

async function model_soft_delete_bulk(Lara\Executor $db): Awaitable<void> {
    $inserted = await Models\SoftDeleteRecord::insert(
        $db,
        shape('id' => 2, 'name' => 'Public'),
    );
    $batch = await Models\SoftDeleteRecord::insertMany($db, vec[
        shape('id' => 3, 'name' => 'Protected'),
    ]);
    Models\SoftDeleteRecord::addGlobalScope('public', $query ==> {
        $query->where(#name, 'Protected', Lara\Comparison::NE);
    });
    $deleted = await Models\SoftDeleteRecord::query($db)
        ->whereIn(#id, vec[2, 3])
        ->delete();
    $skipped = await Models\SoftDeleteRecord::query($db)->where(#id, 2)
        ->update(shape('name' => 'Skipped'));
    $upserted = await Models\SoftDeleteRecord::upsert(
        $db,
        shape('id' => 2, 'name' => 'Changed'),
        shape('name' => 'Changed'),
    );
    $archived = new \HH\Lib\Ref<vec<string>>(vec[]);
    await Models\SoftDeleteRecord::onlyTrashed($db)->chunkById(
        2,
        async $rows ==> {
            foreach ($rows as $row)
                $archived->value[] = $row->getAttribute(#name);
        },
    );
    $restored = await Models\SoftDeleteRecord::onlyTrashed($db)->restore();
    $active = await Models\SoftDeleteRecord::query($db)->pluck(#id);
    $forced =
        await Models\SoftDeleteRecord::query($db)->where(#id, 3)->forceDelete();
    $remaining = await Models\SoftDeleteRecord::query($db)
        ->withoutGlobalScopes()
        ->pluck(#id);
    invariant(
        $inserted === 1 &&
            $batch === 1 &&
            $deleted === 1 &&
            $skipped === 0 &&
            $upserted > 0 &&
            $archived->value === vec['Changed'] &&
            $restored === 1 &&
            $active === vec[2] &&
            $forced === 1 &&
            $remaining === vec[2],
        'Bulk soft delete and restore keep other scopes while force delete uses the base query',
    );
}

final class SoftDeleteReplicaProbe implements Lara\ReadExecutor {
    public int $reads = 0;

    public function __construct(private Lara\Executor $primary) {}

    public function dialect(): Lara\Dialect {
        return $this->primary->dialect();
    }

    public function execute(Lara\Sql $sql): Awaitable<Lara\QueryResult> {
        return $this->primary->execute($sql);
    }

    public async function select(Lara\Sql $_sql): Awaitable<Lara\QueryResult> {
        $this->reads++;
        return shape('rows' => vec[], 'affected' => 0);
    }
}

async function model_soft_delete_creation(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    await Models\SoftDeleteRecord::insert(
        $db,
        shape('id' => 10, 'name' => 'Original'),
    );
    await Models\SoftDeleteRecord::query($db)->where(#id, 10)->delete();

    $creates = new \HH\Lib\Ref(0);
    $restoring = new \HH\Lib\Ref<?Models\SoftDeleteRecord>(null);
    ObservedSoftDeleteRecord::creating($_model ==> {
        $creates->value++;
        return null;
    });
    ObservedSoftDeleteRecord::restoring($model ==> {
        $restoring->value = $model;
        return $model->id === 12 ? false : null;
    });
    try {
        $matched = await ObservedSoftDeleteRecord::query($db)
            ->restoreOrCreate(10, shape('name' => 'Replacement'));
        invariant(
            $creates->value === 0 &&
                $matched is ObservedSoftDeleteRecord &&
                $matched->name === 'Original' &&
                !$matched->wasRecentlyCreated &&
                !$matched->trashed() &&
                $restoring->value is nonnull &&
                \spl_object_hash($restoring->value) ===
                    \spl_object_hash($matched),
            'Find-first restores the matched instance and keeps its existing values',
        );

        $created = await ObservedSoftDeleteRecord::query($db)
            ->restoreOrCreate(11, shape('name' => 'Created'));
        invariant(
            $created is ObservedSoftDeleteRecord &&
                $created->exists &&
                $created->wasRecentlyCreated &&
                $created->getAttribute(#updated_at) === $created->now &&
                \HH\Lib\C\contains(
                    $created->events,
                    tuple('restored', true, false),
                ),
            'The creation path preserves the subclass, factory timestamps, and restore events',
        );

        $first = await ObservedSoftDeleteRecord::query($db)
            ->createOrRestore(12, shape('name' => 'Vetoed'));
        await $first->delete();
        $replica = new SoftDeleteReplicaProbe($db);
        $vetoed = await ObservedSoftDeleteRecord::query($replica)
            ->createOrRestore(12, shape('name' => 'Ignored'));
        invariant(
            $replica->reads === 0 &&
                $creates->value === 3 &&
                $vetoed->trashed() &&
                $vetoed->name === 'Vetoed' &&
                $restoring->value is nonnull &&
                \spl_object_hash($restoring->value) ===
                    \spl_object_hash($vetoed),
            'Create-first tries the factory, looks up a duplicate on the primary, and returns the same model after a restore veto',
        );

        await $db->transaction(async $tx ==> {
            $matchedInTx = await ObservedSoftDeleteRecord::query($tx)
                ->createOrRestore(10, shape('name' => 'Still original'));
            invariant(
                $matchedInTx->name === 'Original' &&
                    \spl_object_hash($matchedInTx->getConnection()) ===
                        \spl_object_hash($tx),
                'A duplicate can be restored through its original transaction executor',
            );
        });
    } finally {
        ObservedSoftDeleteRecord::flushEventListeners();
    }

    $failure = null;
    try {
        await Models\SoftDeleteRecord::query($db)
            ->createOrRestore(99, shape('name' => 'Original'));
    } catch (\Throwable $error) {
        $failure = $error;
    }
    invariant(
        $failure is \PDOException || $failure is \AsyncMysqlQueryException,
        'A duplicate for another primary key preserves the driver error',
    );
}
