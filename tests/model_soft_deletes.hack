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
        return !$halt || $this->veto !== $event;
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
            'CREATE TEMPORARY TABLE soft_delete_records (id BIGINT NOT NULL PRIMARY KEY, name VARCHAR(120) NOT NULL, archived_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        await model_soft_delete_lifecycle($db);
        await model_soft_delete_bulk($db);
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
    $archived = (await Models\SoftDeleteRecord::onlyTrashed($db)->find(1))
        as nonnull;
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
