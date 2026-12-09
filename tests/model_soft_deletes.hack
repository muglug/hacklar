namespace Hacklar\Test;

use namespace App\Models;
use namespace Illuminate\Database\Eloquent;
use namespace Hacklar;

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
    ): Awaitable<Hacklar\EventDecision> {
        $this->events[] =
            tuple($event, $this->exists, $this->isForceDeleting());
        if ($halt && $this->veto === $event)
            return Hacklar\EventDecision::veto();
        return await parent::fireModelEvent($event, $halt);
    }
}

<<__EntryPoint>>
async function model_soft_delete_tests(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:')
    );
    $connections = new \Illuminate\Database\DatabaseManager();
    $connections->add('default', $db, null);
    Eloquent\Model::setConnectionResolver($connections);
    $previousScopes = Models\SoftDeleteRecord::getAllGlobalScopes();
    try {
        await $db->execute(Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE soft_delete_records (id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL UNIQUE, archived_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        await model_soft_delete_lifecycle($db);
        await model_soft_delete_bulk($db);
        await model_soft_delete_creation($db);
        await model_soft_delete_creation_savepoints($db);
        await model_timestamped_upsert($db);
        echo "Eloquent soft deletion, restoration, and force deletion passed\n";
    } finally {
        Models\SoftDeleteRecord::setAllGlobalScopes($previousScopes);
        await $db->close();
    }
}

async function model_soft_delete_lifecycle(
    Hacklar\Executor $db,
): Awaitable<void> {
    $model = new ObservedSoftDeleteRecord(
        $db,
        shape('id' => 1, 'name' => 'Visible'),
    );
    $saved = await $model->save();
    invariant(
        $saved &&
            !$model->trashed() &&
            $model->isSoftDeletable() &&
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
    $invisible = await Models\SoftDeleteRecord::find(1, $db);
    $all = await Models\SoftDeleteRecord::withTrashed()->count();
    $active = await Models\SoftDeleteRecord::withoutTrashed()
        ->count();
    $activeViaFlag = await Models\SoftDeleteRecord::withTrashed(false)->count();
    $archived = await Models\SoftDeleteRecord::onlyTrashed()->findOrFail(1);
    invariant(
        $invisible is null &&
            $all === 1 &&
            $active === 0 &&
            $activeViaFlag === 0 &&
            $archived->getAttribute(#name) === 'Visible',
        'Reads exclude soft-deleted rows by default and allow either explicit selection',
    );
    $livePage = await Models\SoftDeleteRecord::query($db)->paginate(1);
    $trashedPage = await Models\SoftDeleteRecord::query($db)->onlyTrashed()
        ->paginate(1);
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
    $fresh = (await Models\SoftDeleteRecord::find(1, $db)) as nonnull;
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
    $gone = await Models\SoftDeleteRecord::query($db)->withTrashed()->find(1);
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

async function model_soft_delete_bulk(Hacklar\Executor $db): Awaitable<void> {
    $inserted = await Models\SoftDeleteRecord::insert(
        shape('id' => 2, 'name' => 'Public'),
        $db,
    );
    $batch = await Models\SoftDeleteRecord::insertMany(
        vec[
            shape('id' => 3, 'name' => 'Protected'),
        ],
        $db,
    );
    Models\SoftDeleteRecord::addGlobalScope('public', $query ==> {
        $query->where(#name, 'Protected', Hacklar\Comparison::NE);
    });
    $deleted = await Models\SoftDeleteRecord::query($db)
        ->whereIn(#id, vec[2, 3])
        ->delete();
    $skipped = await Models\SoftDeleteRecord::query($db)->where(#id, 2)
        ->update(shape('name' => 'Skipped'));
    $upserted = await Models\SoftDeleteRecord::upsert(
        shape('id' => 2, 'name' => 'Changed'),
        shape('name' => 'Changed'),
        $db,
    );
    $archived = new \HH\Lib\Ref<vec<string>>(vec[]);
    await Models\SoftDeleteRecord::query($db)->onlyTrashed()->chunkById(
        2,
        async ($rows, $_) ==> {
            foreach ($rows as $row)
                $archived->value[] = $row->getAttribute(#name);
            return true;
        },
    );
    $restored = await Models\SoftDeleteRecord::query($db)->onlyTrashed()
        ->restore();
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

final class SoftDeleteReplicaProbe implements Hacklar\ReadExecutor {
    public int $reads = 0;

    public function __construct(private Hacklar\Executor $primary) {}

    public function dialect(): Hacklar\Dialect {
        return $this->primary->dialect();
    }

    public function execute(
        Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        return $this->primary->execute($sql);
    }

    public async function select(
        Hacklar\Sql $_sql,
    ): Awaitable<\HackCompat\QueryResult> {
        $this->reads++;
        return shape('rows' => vec[], 'affected' => 0);
    }
}

async function model_soft_delete_creation(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    await Models\SoftDeleteRecord::insert(
        shape('id' => 10, 'name' => 'Original'),
        $db,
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
        return $model->id === 12 ? Hacklar\EventDecision::veto() : null;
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

function savepoint_listener_write(
    Hacklar\Executor $db,
    int $id,
): Awaitable<\HackCompat\QueryResult> {
    return $db->execute(
        Hacklar\Sql::raw('INSERT INTO creation_listener_writes (id) VALUES (')
            ->then(Hacklar\Sql::value($id))
            ->then(Hacklar\Sql::raw(')')),
    );
}

async function model_soft_delete_creation_savepoints(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE creation_listener_writes (id BIGINT PRIMARY KEY)',
    ));
    await Models\SoftDeleteRecord::insertMany(
        vec[
            shape('id' => 30, 'name' => 'Managed match'),
            shape('id' => 40, 'name' => 'Explicit match'),
        ],
        $db,
    );

    $outer = new \HH\Lib\Ref<?Hacklar\Transaction>(null);
    $committed = new \HH\Lib\Ref<vec<int>>(vec[]);
    $failure = new \DomainException('Failed creation listener');
    ObservedSoftDeleteRecord::creating(async $record ==> {
        $id = $record->id;
        await savepoint_listener_write($record->getConnection(), $id);
        $alias = $outer->value as nonnull;
        await savepoint_listener_write($alias, 1000 + $id);
        $alias->afterCommit(async () ==> {
            $committed->value[] = $id;
        });
        if ($id === 42) throw $failure;
        return null;
    });
    try {
        $router = new Hacklar\ReadWriteConnection($db, null, false);
        await $router->transaction(async $tx ==> {
            $outer->value = $tx;
            $matched = await ObservedSoftDeleteRecord::query($router)
                ->createOrRestore(30, shape('name' => 'Discarded attempt'));
            invariant(
                $matched->name === 'Managed match' &&
                    \spl_object_hash($matched->getConnection()) ===
                        \spl_object_hash($router),
                'Managed duplicate fallback keeps the routed executor',
            );
            $created = await ObservedSoftDeleteRecord::query($db)
                ->createOrRestore(31, shape('name' => 'Managed creation'));
            $managedUpdated =
                await $created->update(shape('name' => 'Managed update'));
            invariant(
                $created->wasRecentlyCreated &&
                    \spl_object_hash($created->getConnection()) ===
                        \spl_object_hash($db) &&
                    $managedUpdated,
                'A created model keeps its managed executor after releasing the savepoint',
            );
        });
        await $db->transaction(async $tx ==> {
            $outer->value = $tx;
            $matched = await ObservedSoftDeleteRecord::query($tx)
                ->createOrRestore(
                    40,
                    shape('name' => 'Rolled back explicit attempt'),
                );
            invariant(
                $matched->name === 'Explicit match' &&
                    \spl_object_hash($matched->getConnection()) ===
                        \spl_object_hash($tx),
                'Explicit duplicate fallback keeps the outer transaction executor',
            );
            $created = await $tx->savepoint(async $_middle ==> {
                return await ObservedSoftDeleteRecord::query($tx)
                    ->createOrRestore(41, shape('name' => 'Nested creation'));
            });
            $explicitUpdated =
                await $created->update(shape('name' => 'Explicit update'));
            invariant(
                $created->wasRecentlyCreated &&
                    \spl_object_hash($created->getConnection()) ===
                        \spl_object_hash($tx) &&
                    $explicitUpdated,
                'A nested successful creation keeps an executor beyond both savepoints',
            );

            $observed = null;
            try {
                await ObservedSoftDeleteRecord::query($tx)
                    ->createOrRestore(42, shape('name' => 'Unrelated failure'));
            } catch (\Throwable $error) {
                $observed = $error;
            }
            invariant(
                $observed is nonnull &&
                    \spl_object_hash($observed) === \spl_object_hash($failure),
                'A failure unrelated to duplicate keys propagates unchanged',
            );
        });
    } finally {
        ObservedSoftDeleteRecord::flushEventListeners();
    }

    await $db->transaction(model_savepoint_sibling_isolation<>);
    $writes = await $db->execute(
        Hacklar\Sql::raw('SELECT id FROM creation_listener_writes ORDER BY id'),
    );
    $ids = \HH\Lib\Vec\map(
        $writes['rows'],
        $row ==> Hacklar\Value::integer($row['id'] ?? null),
    );
    invariant(
        $ids === vec[31, 41, 81, 1031, 1041] &&
            $committed->value === vec[31, 41],
        'Savepoints discard failed listener writes and callbacks while preserving successful writes and siblings',
    );
}

async function model_savepoint_sibling_isolation(
    Hacklar\Transaction $tx,
): Awaitable<void> {
    $started = new \HH\Lib\Ref(false);
    $release = new \HH\Lib\Ref(false);
    $failure = new \DomainException('Roll back only the savepoint');
    $inner = $tx->savepoint(async $_ ==> {
        await savepoint_listener_write($tx, 80);
        $started->value = true;
        while (!$release->value)
            await \HH\Asio\usleep(1000);
        throw $failure;
    });
    while (!$started->value)
        await \HH\Asio\usleep(1000);
    $sibling = savepoint_listener_write($tx, 81);
    $release->value = true;
    try {
        await $inner;
    } catch (\DomainException $error) {
        invariant(
            \spl_object_hash($error) === \spl_object_hash($failure),
            'The inner error is distinct from sibling work',
        );
    }
    await $sibling;
}

async function model_timestamped_upsert(Hacklar\Executor $db): Awaitable<void> {
    $row = shape('id' => 80, 'name' => 'Timestamped upsert');
    $stamp = '2026-12-06 15:01:00';
    $supplied = '2012-03-04 00:00:00';
    $insert = await ObservedSoftDeleteRecord::upsert($row, shape(), $db);
    $record = await Models\SoftDeleteRecord::query($db)->findOrFail(80);
    invariant(
        $insert === 1 && $record->updated_at === $stamp,
        'Upsert inserts omitted optional timestamps from the model clock',
    );

    $conflict = await ObservedSoftDeleteRecord::upsert(
        shape('id' => 80, 'name' => 'Incoming data', 'updated_at' => $supplied),
        shape('name' => 'Conflict data'),
        $db,
    );
    $record = await Models\SoftDeleteRecord::query($db)->findOrFail(80);
    invariant(
        $conflict > 0 &&
            $record->name === 'Conflict data' &&
            $record->updated_at === $supplied,
        'The conflict takes the incoming timestamp and applies the explicit assignments',
    );

    $implicit = await ObservedSoftDeleteRecord::upsert($row, shape(), $db);
    $record = await Models\SoftDeleteRecord::query($db)->findOrFail(80);
    invariant(
        $implicit > 0 &&
            $record->name === 'Conflict data' &&
            $record->updated_at === $stamp,
        'An omitted conflict timestamp advances even with an empty changes shape',
    );

    $explicitNull = await ObservedSoftDeleteRecord::upsert(
        shape('id' => 80, 'name' => 'Incoming data', 'updated_at' => $supplied),
        shape('updated_at' => null),
        $db,
    );
    $record = await Models\SoftDeleteRecord::query($db)->findOrFail(80);
    invariant(
        $explicitNull > 0 && $record->updated_at is null,
        'An explicit conflict null overrides the incoming timestamp',
    );

    $withNull =
        shape('id' => 81, 'name' => 'Explicit null', 'updated_at' => null);
    $insertNull =
        await ObservedSoftDeleteRecord::upsert($withNull, shape(), $db);
    $record = await Models\SoftDeleteRecord::query($db)->findOrFail(81);
    invariant(
        $insertNull === 1 && $record->updated_at is null,
        'An explicit incoming null is also retained on insert',
    );

    await ObservedSoftDeleteRecord::upsert($row, shape(), $db);
    await ObservedSoftDeleteRecord::withoutTimestamps(async () ==> {
        await ObservedSoftDeleteRecord::upsert(
            shape(
                'id' => 80,
                'name' => 'Incoming data',
                'updated_at' => $supplied,
            ),
            shape('name' => 'Suppressed conflict'),
            $db,
        );
        await ObservedSoftDeleteRecord::upsert(
            shape('id' => 82, 'name' => 'Suppressed insert'),
            shape(),
            $db,
        );
    });
    $record = await Models\SoftDeleteRecord::query($db)->findOrFail(80);
    $suppressed = await Models\SoftDeleteRecord::query($db)->findOrFail(82);
    invariant(
        $record->name === 'Suppressed conflict' &&
            $record->updated_at === $stamp &&
            $suppressed->updated_at is null,
        'Suppression leaves both the existing timestamp and nullable insert default intact',
    );
}
