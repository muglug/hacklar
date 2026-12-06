namespace Lara\Test;

use namespace App\Models;
use namespace Lara;
use type HH\Lib\Ref;

final class EventUser extends Models\Users {
    public vec<string> $hooks = vec[];

    <<__Override>>
    protected async function fireModelEvent(
        string $event,
        bool $halt = true,
    ): Awaitable<bool> {
        $this->hooks[] = $event;
        return await parent::fireModelEvent($event, $halt);
    }
}

final class ModelEventCallbackFailed extends \RuntimeException {}

<<__EntryPoint>>
async function model_event_tests(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::connect(
                ':memory:',
            )
    );
    try {
        await $db->execute(Lara\Sql::raw(
            'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
        ));
        await model_event_lifecycle($db);
        await model_event_quiet($db);
        await model_event_soft_deletes($db);
        echo
            "Eloquent typed model events, veto and async quiet writes passed\n";
    } finally {
        EventUser::flushEventListeners();
        Models\Users::flushEventListeners();
        Models\SoftDeleteRecord::flushEventListeners();
        await $db->close();
    }
}

async function model_event_lifecycle(Lara\Executor $db): Awaitable<void> {
    $events = new Ref<vec<(string, string)>>(vec[]);
    $record = (string $event) ==> (Models\Users $model) ==> {
        $events->value[] = tuple($event, \spl_object_hash($model) as string);
        return null;
    };
    $decision = new Ref<?bool>(null);
    EventUser::observe(vec[
        dict[
            'saving' => $record('saving'),
            'updating' => (Models\Users $model) ==> {
                $record('updating')($model);
                return $decision->value;
            },
        ],
        dict['updating' => $record('second updating')],
    ]);
    EventUser::creating($record('creating'));
    EventUser::created($record('created'));
    EventUser::updating($record('third updating'));
    EventUser::updated($model ==> {
        $record('updated')($model);
        return false;
    });
    EventUser::updated($record('second updated'));
    EventUser::saved($record('saved'));
    EventUser::deleting($record('deleting'));
    EventUser::deleted($record('deleted'));
    EventUser::retrieved($record('retrieved'));
    EventUser::saving(async $model ==> {
        await \HH\Asio\later();
        return $record('second saving')($model);
    });
    $user = new EventUser($db, shape(
        'id' => 1,
        'name' => 'Initial',
        'email' => 'events@example.org',
    ));
    $custom = $user->setObservableEvents(vec['initialCustom']);
    $custom->addObservableEvents('otherCustom', 'initialCustom');
    $custom->addObservableEvents(vec['lastCustom']);
    $custom->removeObservableEvents('initialCustom', 'lastCustom');
    invariant(
        \HH\Lib\Vec\take(
            \HH\Lib\Vec\reverse($custom->getObservableEvents()),
            1,
        ) ===
            vec['otherCustom'],
        'Model observables retain custom names and suppress repeated additions',
    );

    $saved = await $user->save();
    $id = \spl_object_hash($user) as string;
    invariant(
        $saved &&
            $events->value ===
                vec[
                    tuple('saving', $id),
                    tuple('second saving', $id),
                    tuple('creating', $id),
                    tuple('created', $id),
                    tuple('saved', $id),
                ] &&
            $user->hooks === vec['saving', 'creating', 'created', 'saved'],
        'Create awaits listeners in order and passes the same model to hooks and listeners',
    );

    $events->value = vec[];
    $decision->value = false;
    $denied = await $user->update(shape('name' => 'Vetoed'));
    $persisted = (await Models\Users::find($db, 1)) as nonnull;
    invariant(
        !$denied &&
            $persisted->name === 'Initial' &&
            $events->value ===
                vec[
                    tuple('saving', $id),
                    tuple('second saving', $id),
                    tuple('updating', $id),
                ],
        'A false response stops later listeners and vetoes the update',
    );

    $events->value = vec[];
    $decision->value = true;
    $updated = await $user->update(shape('name' => 'Accepted'));
    invariant(
        $updated &&
            $user->name === 'Accepted' &&
            $events->value ===
                vec[
                    tuple('saving', $id),
                    tuple('second saving', $id),
                    tuple('updating', $id),
                    tuple('updated', $id),
                    tuple('saved', $id),
                ],
        'True stops the halting listener chain without veto, and false stops only its nonhalting event',
    );

    $events->value = vec[];
    $decision->value = null;
    $continued = await $user->update(shape('score' => 7));
    $retrieved = (await EventUser::find($db, 1)) as nonnull;
    $retrievedId = \spl_object_hash($retrieved) as string;
    invariant(
        $continued &&
            $retrievedId !== $id &&
            $events->value ===
                vec[
                    tuple('saving', $id),
                    tuple('second saving', $id),
                    tuple('updating', $id),
                    tuple('second updating', $id),
                    tuple('third updating', $id),
                    tuple('updated', $id),
                    tuple('saved', $id),
                    tuple('retrieved', $retrievedId),
                ],
        'Null continues propagation and a retrieved event sees the newly hydrated model',
    );
    $events->value = vec[];
    $deleted = await $user->delete();
    invariant(
        $deleted === true &&
            $events->value ===
                vec[tuple('deleting', $id), tuple('deleted', $id)],
        'Delete emits its ordered lifecycle events',
    );

    $base = new Ref(0);
    Models\Users::retrieved($model ==> {
        if ($model->exists) $base->value++;
        return null;
    });
    $savedBase = await Models\Users::create($db, shape(
        'id' => 2,
        'name' => 'Base instance',
        'email' => 'base@example.org',
    ));
    invariant($savedBase->exists, 'The base fixture was saved');
    EventUser::flushEventListeners();
    $events->value = vec[];
    $baseLookup = await Models\Users::find($db, 2);
    $childLookup = await EventUser::find($db, 2);
    invariant(
        $baseLookup is nonnull &&
            $childLookup is nonnull &&
            $base->value === 1 &&
            $events->value === vec[],
        'Flushing one concrete class leaves the base registry and old observers isolated',
    );
}

async function model_event_quiet(Lara\Executor $db): Awaitable<void> {
    $count = new Ref(0);
    EventUser::observe(dict[
        'retrieved' => $_model ==> {
            $count->value++;
            return null;
        },
        'saving' => $_model ==> false,
        'deleting' => $_model ==> false,
    ]);
    $user = new EventUser($db, shape(
        'id' => 3,
        'name' => 'Quiet',
        'email' => 'quiet@example.org',
    ));
    $saved = await $user->saveQuietly();
    $updated = await $user->updateQuietly(shape('name' => 'Quiet update'));
    invariant(
        $saved &&
            $updated &&
            $user->name === 'Quiet update' &&
            $user->hooks === vec[],
        'Quiet save and partial update bypass both registered vetoes and subclass hooks',
    );
    $silent = Models\Users::withoutEvents(async () ==> {
        await \HH\Asio\later();
        return await EventUser::withoutEvents(() ==> EventUser::find($db, 3));
    });
    $normal = await EventUser::find($db, 3);
    $quiet = await $silent;
    invariant(
        $normal is EventUser &&
            $quiet is EventUser &&
            $count->value === 1 &&
            $normal->hooks === vec['retrieved'] &&
            $quiet->hooks === vec[],
        'Nested silence survives suspension without leaking to an independent lookup',
    );
    try {
        await EventUser::withoutEvents(async () ==> {
            await \HH\Asio\later();
            throw new ModelEventCallbackFailed();
        });
        invariant_violation('Expected callback failure');
    } catch (ModelEventCallbackFailed $_) {
        $lookup = await EventUser::find($db, 3);
        invariant(
            $lookup is nonnull && $count->value === 2,
            'Failure unwinds silence',
        );
    }
    $deleted = await $user->deleteQuietly();
    invariant(
        $deleted === true && !$user->exists && $user->hooks === vec[],
        'Quiet deletion bypasses vetoes and updates the same model',
    );
}

async function model_event_soft_deletes(Lara\Executor $db): Awaitable<void> {
    await $db->execute(Lara\Sql::raw(
        'CREATE TEMPORARY TABLE soft_delete_records (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, archived_at DATETIME NULL, updated_at DATETIME NULL)',
    ));
    $events = new Ref<vec<string>>(vec[]);
    $allow = new Ref(false);
    Models\SoftDeleteRecord::softDeleted($record ==> {
        if ($record->trashed() && $record->exists) $events->value[] = 'trashed';
        return null;
    });
    Models\SoftDeleteRecord::restoring($record ==> {
        if ($record->trashed()) $events->value[] = 'restoring';
        return $allow->value ? null : false;
    });
    Models\SoftDeleteRecord::restored($record ==> {
        if (!$record->trashed()) $events->value[] = 'restored';
        return null;
    });
    Models\SoftDeleteRecord::forceDeleting($record ==> {
        if ($record->exists) $events->value[] = 'forceDeleting';
        return $allow->value ? null : false;
    });
    Models\SoftDeleteRecord::forceDeleted($record ==> {
        if (!$record->exists) $events->value[] = 'forceDeleted';
        return null;
    });
    $record = await Models\SoftDeleteRecord::create(
        $db,
        shape('id' => 1, 'name' => 'Archive'),
    );
    $archived = await $record->delete();
    $vetoed = await $record->restore();
    $quietRestore = await $record->restoreQuietly();
    $archivedAgain = await $record->delete();
    $blockedForce = await $record->forceDelete();
    $quietForce = await $record->forceDeleteQuietly();
    invariant(
        $archived === true &&
            !$vetoed &&
            $quietRestore &&
            $archivedAgain === true &&
            $blockedForce === false &&
            $quietForce === true &&
            !$record->exists &&
            $events->value ===
                vec['trashed', 'restoring', 'trashed', 'forceDeleting'],
        'Quiet soft-delete operations bypass registered restore and force-delete vetoes',
    );

    $allow->value = true;
    $events->value = vec[];
    $next = await Models\SoftDeleteRecord::create(
        $db,
        shape('id' => 2, 'name' => 'Archive again'),
    );
    await $next->delete();
    await $next->restore();
    await $next->forceDelete();
    invariant(
        !$next->exists &&
            $events->value ===
                vec[
                    'trashed',
                    'restoring',
                    'restored',
                    'forceDeleting',
                    'forceDeleted',
                ],
        'Soft-delete events observe model state at the same lifecycle points as ordinary hooks',
    );
}
