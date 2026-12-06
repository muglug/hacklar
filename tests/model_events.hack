namespace Hacklar\Test;

use namespace App\Models;
use namespace Hacklar;
use type HH\Lib\Ref;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\Attributes\ObservedBy;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Support\Testing\Fakes\EventFake;

final class EventUser extends Models\Users {
    public vec<string> $hooks = vec[];

    <<__Override>>
    protected async function fireModelEvent(
        string $event,
        bool $halt = true,
    ): Awaitable<Hacklar\EventDecision> {
        $this->hooks[] = $event;
        return await parent::fireModelEvent($event, $halt);
    }
}

final class ModelEventCallbackFailed extends \RuntimeException {}

<<
    ObservedBy(ParentUserObserver::class),
    __Sealed(ChildObservedUser::class, RetriedObservedUser::class),
>>
class DeclaredObserverUser extends Models\Users {
    public vec<string> $trace = vec[];
}

<<ObservedBy(ChildUserObserver::class, OtherUserObserver::class)>>
final class ChildObservedUser extends DeclaredObserverUser {}

final class ParentUserObserver implements Hacklar\ModelObserverProvider {
    public static int $registrations = 0;

    public static function registration(): Hacklar\ModelObserverRegistration {
        self::$registrations++;
        return
            Hacklar\ModelObserverRegistration::forModel<DeclaredObserverUser>(
                dict[
                    'saving' => (DeclaredObserverUser $model) ==> {
                        $model->trace[] = 'parent';
                        return null;
                    },
                ],
            );
    }
}

final class ChildUserObserver implements Hacklar\ModelObserverProvider {
    public static function registration(): Hacklar\ModelObserverRegistration {
        return Hacklar\ModelObserverRegistration::forModel<ChildObservedUser>(
            dict[
                'saving' => (ChildObservedUser $model) ==> {
                    $model->trace[] = 'child';
                    return null;
                },
            ],
        );
    }
}

final class OtherUserObserver implements Hacklar\ModelObserverProvider {
    public static function registration(): Hacklar\ModelObserverRegistration {
        return Hacklar\ModelObserverRegistration::forModel<ChildObservedUser>(
            dict[
                'saving' => (ChildObservedUser $model) ==> {
                    $model->trace[] = 'other';
                    return null;
                },
            ],
        );
    }
}

<<ObservedBy(RetryUserObserver::class)>>
final class RetriedObservedUser extends DeclaredObserverUser {}

final class RetryUserObserver implements Hacklar\ModelObserverProvider {
    public static bool $wrongModel = true;

    public static function registration(): Hacklar\ModelObserverRegistration {
        if (self::$wrongModel) {
            return Hacklar\ModelObserverRegistration::forModel<Models\Posts>(
                dict[
                    'saving' => $_ ==> null,
                ],
            );
        }
        return Hacklar\ModelObserverRegistration::forModel<RetriedObservedUser>(
            dict[
                'saving' => (RetriedObservedUser $model) ==> {
                    $model->trace[] = 'retried';
                    return null;
                },
            ],
        );
    }
}

final class SavingUserEvent {
    public function __construct(public Models\Users $model) {}
}

final class SavedUserEvent {
    public function __construct(public Models\Users $model) {}
}

final class DispatchedEventUser extends Models\Users {
    private static dict<string, Hacklar\ModelEventDispatch<Models\Users>>
        $events = dict[];

    public static function configureEvents(
        Dispatcher<SavingUserEvent> $saving,
        Dispatcher<SavedUserEvent> $saved,
    ): void {
        self::$events = dict[
            'saving' => Hacklar\ModelEventDispatch::using<
                Models\Users,
                SavingUserEvent,
            >($saving, $model ==> new SavingUserEvent($model)),
            'saved' => Hacklar\ModelEventDispatch::using<
                Models\Users,
                SavedUserEvent,
            >($saved, $model ==> new SavedUserEvent($model)),
        ];
    }

    <<__Override>>
    protected static function customModelEvents(
    ): dict<string, Hacklar\ModelEventDispatch<Models\Users>> {
        return self::$events;
    }
}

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
        await $db->execute(Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
        ));
        await model_event_lifecycle($db);
        await model_event_quiet($db);
        await model_event_soft_deletes($db);
        await custom_model_events($db);
        await dispatcher_event_decisions();
        await declared_model_observers($db);
        echo
            "Eloquent typed model events, veto and async quiet writes passed\n";
    } finally {
        EventUser::flushEventListeners();
        Models\Users::flushEventListeners();
        Models\SoftDeleteRecord::flushEventListeners();
        DispatchedEventUser::flushEventListeners();
        await $db->close();
    }
}

async function declared_model_observers(Connection $db): Awaitable<void> {
    invariant(
        ChildObservedUser::resolveObserveAttributes() ===
            vec[
                ParentUserObserver::class,
                ChildUserObserver::class,
                OtherUserObserver::class,
            ],
        'Observer declarations resolve from parent to child and retain list order',
    );
    ChildObservedUser::saving($model ==> {
        invariant(
            $model is ChildObservedUser,
            'The child listener receives its model',
        );
        $model->trace[] = 'manual';
        return null;
    });
    ChildObservedUser::observe(
        Hacklar\ModelObserverRegistration::forModel<ChildObservedUser>(dict[
            'saving' => (ChildObservedUser $model) ==> {
                $model->trace[] = 'registered';
                return null;
            },
        ]),
    );
    $child = await ChildObservedUser::create($db, shape(
        'id' => 20,
        'name' => 'Child',
        'email' => 'child-observer@example.org',
    ));
    $other = await ChildObservedUser::findOrFail($db, 20);
    invariant(
        $child is ChildObservedUser &&
            $child->trace ===
                vec['parent', 'child', 'other', 'manual', 'registered'] &&
            $other is ChildObservedUser &&
            ParentUserObserver::$registrations === 1,
        'Explicit registration boots discovered listeners first and repeated models do not duplicate them',
    );
    $parent = await DeclaredObserverUser::create($db, shape(
        'id' => 21,
        'name' => 'Parent',
        'email' => 'parent-observer@example.org',
    ));
    invariant(
        $parent is DeclaredObserverUser && $parent->trace === vec['parent'],
        'Parent models keep their own listener list',
    );

    try {
        new RetriedObservedUser($db);
        invariant_violation(
            'Expected the observer declaration to reject the unrelated model',
        );
    } catch (\InvalidArgumentException $error) {
        invariant(
            \HH\Lib\Str\contains($error->getMessage(), 'cannot observe'),
            'An incompatible observer fails while constructing the model',
        );
    }
    RetryUserObserver::$wrongModel = false;
    $retried = await RetriedObservedUser::create($db, shape(
        'id' => 22,
        'name' => 'Retry',
        'email' => 'retry-observer@example.org',
    ));
    invariant(
        $retried is RetriedObservedUser &&
            $retried->trace === vec['parent', 'retried'],
        'A boot retry does not duplicate listeners registered before the failure',
    );
    ChildObservedUser::flushEventListeners();
    $unobserved = await ChildObservedUser::create($db, shape(
        'id' => 23,
        'name' => 'Flushed',
        'email' => 'flush-observer@example.org',
    ));
    invariant(
        $unobserved is ChildObservedUser && $unobserved->trace === vec[],
        'Flushing listeners leaves the concrete model booted',
    );
}
async function custom_model_events(Connection $db): Awaitable<void> {
    $saving = new Dispatcher<SavingUserEvent>();
    $saved = new Dispatcher<SavedUserEvent>();
    $before = new Ref<?Hacklar\EventDecision>(null);
    $after = new Ref<?Hacklar\EventDecision>(null);
    $trace = new Ref<vec<string>>(vec[]);
    $user = new DispatchedEventUser($db, shape(
        'id' => 4,
        'name' => 'Custom',
        'email' => 'custom@example.org',
    ));
    DispatchedEventUser::configureEvents($saving, $saved);
    $saving->listenForResponse(async $event ==> {
        await \HH\Asio\later();
        $trace->value[] = 'custom saving';
        invariant(
            $event->model === $user,
            'The saving event carries the live model',
        );
        return $before->value;
    });
    $saved->listenForResponse(async $event ==> {
        $trace->value[] = 'custom saved';
        invariant(
            $event->model->exists,
            'The saved event observes the persisted model',
        );
        return $after->value;
    });
    $saved->listen(async $_ ==> {
        $trace->value[] = 'next saved';
    });
    DispatchedEventUser::saving($_ ==> {
        $trace->value[] = 'named saving';
        return null;
    });
    DispatchedEventUser::saved($_ ==> {
        $trace->value[] = 'named saved';
        return null;
    });

    $created = await $user->save();
    invariant(
        $created &&
            $trace->value ===
                vec[
                    'custom saving',
                    'named saving',
                    'custom saved',
                    'next saved',
                    'named saved',
                ],
        'Custom listeners run before named listeners and null allows fallback',
    );
    $trace->value = vec[];
    $before->value = Hacklar\EventDecision::veto();
    $vetoed = await $user->update(shape('name' => 'Vetoed'));
    $persisted = await Models\Users::findOrFail($db, 4);
    invariant(
        !$vetoed &&
            $persisted->name === 'Custom' &&
            $trace->value === vec['custom saving'],
        'A typed custom veto prevents the write and skips the named event',
    );
    $trace->value = vec[];
    $before->value = Hacklar\EventDecision::allow();
    $after->value = Hacklar\EventDecision::veto();
    $written = await $user->update(shape('name' => 'Accepted'));
    invariant(
        $written &&
            $user->name === 'Accepted' &&
            $trace->value ===
                vec['custom saving', 'custom saved', 'named saved'],
        'A veto on a notification stops its custom listeners and permits named fallback',
    );
    $trace->value = vec[];
    $after->value = Hacklar\EventDecision::allow();
    $quiet = await $user->saveQuietly();
    invariant(
        $quiet && $trace->value === vec[],
        'Quiet writes skip both sets of listeners',
    );

    $saving->forget();
    $saved->listenAfterCommit(async $_ ==> {
        $trace->value[] = 'committed';
    });
    await $db->transaction(async $tx ==> {
        $row = await DispatchedEventUser::findOrFail($tx, 4);
        $updated = await $row->update(shape('name' => 'Transactional'));
        invariant(
            $updated &&
                $trace->value ===
                    vec['named saving', 'custom saved', 'next saved'],
            'Custom after-commit listeners wait for the model transaction to commit',
        );
    });
    invariant(
        $trace->value ===
            vec['named saving', 'custom saved', 'next saved', 'committed'],
        'Commit releases the custom listener and an allow result skips named fallback',
    );
    $trace->value = vec[];
    try {
        await $db->transaction(async $_tx ==> {
            await $user->update(shape('name' => 'Rolled back'));
            throw new ModelEventCallbackFailed();
        });
        invariant_violation('Expected the ambient transaction to roll back');
    } catch (ModelEventCallbackFailed $_) {
        $persisted = await Models\Users::findOrFail($db, 4);
        invariant(
            $persisted->name === 'Transactional' &&
                $trace->value ===
                    vec['named saving', 'custom saved', 'next saved'],
            'A model attached to its ordinary connection defers listeners in the ambient transaction',
        );
    }
    $trace->value = vec[];
    DispatchedEventUser::flushEventListeners();
    $cleared = await $user->update(shape('name' => 'Cleared'));
    invariant(
        $cleared && $trace->value === vec[],
        'Flushing clears both custom and named listeners',
    );
}

async function dispatcher_event_decisions(): Awaitable<void> {
    $trace = new Ref<vec<string>>(vec[]);
    $events = new EventFake<string>($event ==> $event === 'intercepted');
    $events->listen(async $event ==> {
        $trace->value[] = $event;
    });
    $events->listenForResponse(async $_ ==> Hacklar\EventDecision::veto());
    $events->listen(async $_ ==> {
        $trace->value[] = 'skipped';
    });
    await $events->dispatch('intercepted');
    $fakeResponses = await $events->dispatchResponses('intercepted');
    $fakeDecision = await $events->until('intercepted');
    $decision = await $events->until('ordinary');
    $responses = await $events->dispatchResponses('ordinary');
    invariant(
        $fakeResponses === vec[] &&
            $fakeDecision is null &&
            $decision is Hacklar\EventDecision &&
            $decision->isVeto() &&
            $responses === vec[null] &&
            $trace->value === vec['ordinary', 'ordinary'] &&
            $events->recorded() ===
                vec['intercepted', 'intercepted', 'intercepted'],
        'Dispatch and until stop at a veto, and the fake records each intercepted event once',
    );
}

async function model_event_lifecycle(Hacklar\Executor $db): Awaitable<void> {
    $events = new Ref<vec<(string, string)>>(vec[]);
    $record = (string $event) ==> (Models\Users $model) ==> {
        $events->value[] = tuple($event, \spl_object_hash($model) as string);
        return null;
    };
    $decision = new Ref<?Hacklar\EventDecision>(null);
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
        return Hacklar\EventDecision::veto();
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
    $decision->value = Hacklar\EventDecision::veto();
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
        'A veto decision stops later listeners and prevents the update',
    );

    $events->value = vec[];
    $decision->value = Hacklar\EventDecision::allow();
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
        'Allow ends a halting event, and a veto on a nonhalting event only stops propagation',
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

async function model_event_quiet(Hacklar\Executor $db): Awaitable<void> {
    $count = new Ref(0);
    EventUser::observe(dict[
        'retrieved' => $_model ==> {
            $count->value++;
            return null;
        },
        'saving' => $_model ==> Hacklar\EventDecision::veto(),
        'deleting' => $_model ==> Hacklar\EventDecision::veto(),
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

async function model_event_soft_deletes(Hacklar\Executor $db): Awaitable<void> {
    await $db->execute(Hacklar\Sql::raw(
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
        return $allow->value ? null : Hacklar\EventDecision::veto();
    });
    Models\SoftDeleteRecord::restored($record ==> {
        if (!$record->trashed()) $events->value[] = 'restored';
        return null;
    });
    Models\SoftDeleteRecord::forceDeleting($record ==> {
        if ($record->exists) $events->value[] = 'forceDeleting';
        return $allow->value ? null : Hacklar\EventDecision::veto();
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
