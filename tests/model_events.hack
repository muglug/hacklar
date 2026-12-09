namespace Hacklar\Test;

use namespace App\Models;
use namespace Hacklar;
use namespace HH\Lib\C;
use type HH\Lib\Ref;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Contracts\Console\Kernel as ConsoleKernel;
use type Illuminate\Contracts\Http\Kernel as HttpKernel;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\Attributes\ObservedBy;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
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

final class ApplicationEventUser extends Models\Users {
    public vec<string> $trace = vec[];
}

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
            : \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:')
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
        await event_fake_assertions();
        await declared_model_observers($db);
        await application_model_events($db);
        await model_dispatcher_overrides($db);
        await forget_selected_model_events($db);
        echo
            "Eloquent typed model events, veto and async quiet writes passed\n";
    } finally {
        ApplicationEventUser::flushEventListeners();
        EventUser::flushEventListeners();
        Models\Users::flushEventListeners();
        Models\SoftDeleteRecord::flushEventListeners();
        DispatchedEventUser::flushEventListeners();
        await $db->close();
    }
}

async function application_model_events(Connection $db): Awaitable<void> {
    $make = (int $id, string $name) ==> new ApplicationEventUser($db, shape(
        'id' => $id,
        'name' => $name,
        'email' => $name.'@example.org',
    ));
    $first = $make(80, 'first');
    $veto = $make(81, 'veto');
    $quiet = $make(82, 'quiet');
    $second = $make(83, 'second');
    $deferred = $make(84, 'deferred');
    $fromConsole = $make(85, 'console');
    $localVeto = $make(86, 'local-veto');
    ApplicationEventUser::saving($model ==> {
        $user = $model as ApplicationEventUser;
        $user->trace[] = 'local saving';
        return
            $user->name === 'local-veto' ? Hacklar\EventDecision::veto() : null;
    });
    ApplicationEventUser::saved($model ==> {
        $user = $model as ApplicationEventUser;
        $user->trace[] = 'local saved';
        return null;
    });

    $app = Application::configure()
        ->withRouting(($router, $_services) ==> {
            $router->addRoute(
                Hacklar\Method::POST,
                '/user',
                async $request ==> {
                    $request->deferred->push(async () ==> {
                        invariant(
                            await $deferred->save(),
                            'Deferred write succeeds',
                        );
                    });
                    return new Response('', await $first->save() ? 201 : 409);
                },
            );
            $router->addRoute(Hacklar\Method::POST, '/quiet', async $_ ==> {
                await \HH\Asio\later();
                return
                    new Response('', await $quiet->saveQuietly() ? 201 : 409);
            });
            $router->addRoute(
                Hacklar\Method::POST,
                '/local-veto',
                async $_ ==> {
                    return
                        new Response('', await $localVeto->save() ? 201 : 409);
                },
            );
        })
        ->create();
    $otherApp = Application::configure()
        ->withRouting(($router, $_services) ==> {
            $router->addRoute(Hacklar\Method::POST, '/veto', async $_ ==> {
                return new Response('', await $veto->save() ? 201 : 409);
            });
            $router->addRoute(Hacklar\Method::POST, '/user', async $_ ==> {
                return new Response('', await $second->save() ? 201 : 409);
            });
        })
        ->create();
    $events = $app->get<Hacklar\ModelEvents>()->dispatcher;
    $otherEvents = $otherApp->get<Hacklar\ModelEvents>()->dispatcher;
    $events->listen(async $event ==> {
        $user = $event->model<ApplicationEventUser>();
        if ($user is null) return null;
        await \HH\Asio\later();
        invariant(
            $event->modelClass === (nameof ApplicationEventUser) &&
                $event->model<Models\Posts>() is null &&
                ApplicationEventUser::getEventDispatcher() === $events,
            'An application event carries its concrete model and stays scoped across awaits',
        );
        switch ($event->event) {
            case 'saving':
                invariant(
                    C\last($user->trace) === 'local saving',
                    'Exact model listeners run before application listeners',
                );
                $user->trace[] = 'app saving';
                $user->bio = 'app';
                return null;
            case 'saved':
                $user->trace[] = 'app saved';
                return Hacklar\EventDecision::veto();
            default:
                return null;
        }
    });
    $events->listen(async $event ==> {
        invariant($event->event !== 'saved', 'An after-veto stops propagation');
    });
    $otherEvents->listen(async $event ==> {
        $user = $event->model<ApplicationEventUser>();
        if ($event->event !== 'saving' || $user is null) return null;
        await \HH\Asio\later();
        invariant(
            $event->name() ===
                'eloquent.saving: '.(nameof ApplicationEventUser) &&
                ApplicationEventUser::getEventDispatcher() === $otherEvents,
            'A concurrent application uses its own dispatcher and canonical event name',
        );
        $user->trace[] = 'other app saving';
        return $user === $veto ? Hacklar\EventDecision::veto() : null;
    });

    $http = $app->get<HttpKernel>();
    $request = new Request('POST', '/user');
    concurrent {
        $created = await $http->handle($request);
        $rejected = await $otherApp->handle(new Request('POST', '/veto'));
    }
    invariant(
        $created->status === 201 &&
            $rejected->status === 409 &&
            $first->trace ===
                vec['local saving', 'app saving', 'local saved', 'app saved'] &&
            $veto->trace === vec['local saving', 'other app saving'] &&
            $first->bio === 'app' &&
            !$veto->exists &&
            ApplicationEventUser::getEventDispatcher() is null,
        'App listeners mutate the live model, veto before writes and remain isolated',
    );
    $persisted = await Models\Users::findOrFail(80, $db);
    $missing = await Models\Users::find(81, $db);
    invariant(
        $persisted->bio === 'app' && $missing is null,
        'The database reflects both decisions',
    );

    concurrent {
        $silenced = await $app->handle(new Request('POST', '/quiet'));
        $regular = await $otherApp->handle(new Request('POST', '/user'));
    }
    $locallyRejected = await $app->handle(new Request('POST', '/local-veto'));
    invariant(
        $silenced->status === 201 &&
            $regular->status === 201 &&
            $quiet->trace === vec[] &&
            $second->trace ===
                vec['local saving', 'other app saving', 'local saved'] &&
            $locallyRejected->status === 409 &&
            $localVeto->trace === vec['local saving'],
        'Quiet operations affect only their branch and an exact veto skips app listeners',
    );

    await $http->terminate($request, $created);
    $app->get<Artisan>()
        ->command('example:save', 0, 0, async $_ ==> {
            invariant(await $fromConsole->save(), 'Console write succeeds');
        });
    $status = await $app->get<ConsoleKernel>()->handle(vec['example:save']);
    invariant(
        $status === 0 &&
            C\last($deferred->trace) === 'app saved' &&
            C\last($fromConsole->trace) === 'app saved',
        'HTTP termination and console commands run within application scope',
    );

    $committed = new Ref<vec<int>>(vec[]);
    $events->listenAfterCommit(async $event ==> {
        $user = $event->model<ApplicationEventUser>();
        if ($user is nonnull && $event->event === 'created')
            $committed->value[] = $user->id;
    });
    $during = $make(87, 'during');
    await $app->runWithModelEvents(
        () ==> $db->transaction(async $_ ==> {
            invariant(await $during->save(), 'Transactional write succeeds');
            invariant(
                $committed->value === vec[],
                'App listeners wait for commit',
            );
        }),
    );
    try {
        $rollback = $make(88, 'rollback');
        await $app->runWithModelEvents(
            () ==> $db->transaction(async $_ ==> {
                invariant(await $rollback->save(), 'The write itself succeeds');
                throw new ModelEventCallbackFailed();
            }),
        );
    } catch (ModelEventCallbackFailed $_) {
        // Check the database and listeners after the save rolls back.
    }
    $missing = await Models\Users::find(88, $db);
    invariant(
        $committed->value === vec[87] && $missing is null,
        'Commit dispatches application listeners and rollback discards them',
    );
}

async function model_dispatcher_overrides(Connection $db): Awaitable<void> {
    EventUser::flushEventListeners();
    $make = (int $id) ==> new EventUser($db, shape(
        'id' => $id,
        'name' => 'Dispatcher',
        'email' => (string)$id.'@dispatcher.test',
    ));
    $requestUser = $make(90);
    $ordinary = $make(91);
    $disabled = $make(92);
    $quiet = $make(93);
    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $router->addRoute(Hacklar\Method::POST, '/create', async $_ ==> {
            await \HH\Asio\later();
            return new Response('', await $requestUser->save() ? 201 : 409);
        });
    })
        ->create();
    $events = $app->get<Hacklar\ModelEvents>();
    $original = $events->dispatcher;
    $replacement = new Dispatcher<Hacklar\ModelLifecycleEvent>();
    $original->listen(async $event ==> {
        $user = $event->model<EventUser>();
        if ($user is nonnull && $event->event === 'saving')
            $user->bio = 'original';
    });
    $replacement->listen(async $event ==> {
        $user = $event->model<EventUser>();
        if ($user is null || $event->event !== 'saving') return null;
        await \HH\Asio\later();
        $user->bio = 'replacement';
        return $user->id === 97 ? Hacklar\EventDecision::veto() : null;
    });
    $originalCommits = new Ref<vec<int>>(vec[]);
    $replacementCommits = new Ref<vec<int>>(vec[]);
    $original->listenAfterCommit(async $event ==> {
        $user = $event->model<EventUser>();
        if ($user is nonnull && $event->event === 'created')
            $originalCommits->value[] = $user->id;
    });
    $replacement->listenAfterCommit(async $event ==> {
        $user = $event->model<EventUser>();
        if ($user is nonnull && $event->event === 'created')
            $replacementCommits->value[] = $user->id;
    });

    await $app->runWithModelEvents(async () ==> {
        concurrent {
            $response = await EventUser::setEventDispatcher(
                $replacement,
                () ==> $app->get<HttpKernel>()
                    ->handle(new Request('POST', '/create')),
            );
            $saved = await $ordinary->save();
            $silent = await EventUser::unsetEventDispatcher(async () ==> {
                await \HH\Asio\later();
                invariant(
                    EventUser::getEventDispatcher() is null,
                    'An explicit unset shadows the application dispatcher',
                );
                return await $disabled->save();
            });
        }
        invariant(
            $response->status === 201 &&
                $saved &&
                $silent &&
                $requestUser->bio === 'replacement' &&
                $ordinary->bio === 'original' &&
                $disabled->hooks === vec[] &&
                $disabled->bio is null &&
                EventUser::getEventDispatcher() === $original,
            'Dispatcher overrides cross HTTP boundaries and stay isolated between sibling operations',
        );
        $savedQuietly = await EventUser::setEventDispatcher(
            $replacement,
            () ==> $quiet->saveQuietly(),
        );
        invariant(
            $savedQuietly && $quiet->hooks === vec[] && $quiet->bio is null,
            'Quiet writes suppress a replacement dispatcher',
        );
        try {
            EventUser::setEventDispatcher($replacement, () ==> {
                throw new ModelEventCallbackFailed();
            });
        } catch (ModelEventCallbackFailed $_) {
            invariant(
                EventUser::getEventDispatcher() === $original,
                'A throwing override restores the surrounding dispatcher',
            );
        }
        $inside = $make(94);
        $outside = $make(95);
        await $db->transaction(async $_tx ==> {
            $created = await EventUser::setEventDispatcher(
                $replacement,
                () ==> $inside->save(),
            );
            $after = await $outside->save();
            invariant(
                $created &&
                    $after &&
                    $originalCommits->value === vec[91] &&
                    $replacementCommits->value === vec[90],
                'Both dispatchers defer their own callbacks until commit',
            );
        });
        $vetoed = $make(97);
        $written = await EventUser::setEventDispatcher(
            $replacement,
            () ==> $vetoed->save(),
        );
        invariant(
            !$written && !$vetoed->exists,
            'A replacement before-listener can veto a write',
        );
    });
    invariant(
        $originalCommits->value === vec[91, 95] &&
            $replacementCommits->value === vec[90, 94] &&
            EventUser::getEventDispatcher() is null,
        'Commit releases the callbacks selected when each model event fired',
    );

    $events->dispatcher = $replacement;
    $serviceReplacement = $make(96);
    $saved = await $app->runWithModelEvents(() ==> $serviceReplacement->save());
    invariant(
        $saved && $serviceReplacement->bio === 'replacement',
        'Application registration can replace the default dispatcher',
    );
}

async function forget_selected_model_events(Connection $db): Awaitable<void> {
    DispatchedEventUser::flushEventListeners();
    EventUser::flushEventListeners();
    $trace = new Ref<vec<string>>(vec[]);
    $saving = new Dispatcher<SavingUserEvent>();
    $saved = new Dispatcher<SavedUserEvent>();
    DispatchedEventUser::configureEvents($saving, $saved);
    $saving->listen(async $_ ==> {
        $trace->value[] = 'custom saving';
    });
    $saved->listen(async $_ ==> {
        $trace->value[] = 'custom saved';
    });
    DispatchedEventUser::observe(dict[
        'saving' => $_ ==> {
            $trace->value[] = 'local saving';
            return null;
        },
        'saved' => $_ ==> {
            $trace->value[] = 'local saved';
            return null;
        },
    ]);
    DispatchedEventUser::saving($_ ==> {
        $trace->value[] = 'second saving';
        return null;
    });
    EventUser::saving($_ ==> {
        $trace->value[] = 'other model';
        return null;
    });
    $user = new DispatchedEventUser($db, shape(
        'id' => 98,
        'name' => 'Selective',
        'email' => 'selective@example.test',
    ));
    DispatchedEventUser::forgetModelEventListeners('saving');
    invariant(
        await $user->save(),
        'Standalone writes still dispatch custom and local listeners',
    );
    invariant(
        $trace->value === vec['custom saving', 'custom saved', 'local saved'],
        'Forgetting a phase removes all of its exact callbacks and preserves other phases and custom dispatch',
    );
    $trace->value = vec[];
    $app = new Application();
    $app->get<Hacklar\ModelEvents>()
        ->dispatcher
        ->listen(async $event ==> {
            if ($event->event === 'saved')
                $trace->value[] = 'application saved';
        });
    DispatchedEventUser::forgetModelEventListeners(vec['saving', 'saved']);
    $silent = await $app->runWithModelEvents(
        () ==> DispatchedEventUser::unsetEventDispatcher(() ==> $user->save()),
    );
    invariant(
        $silent && $trace->value === vec[],
        'Unsetting suppresses even custom object model events',
    );
    $enabled = await $app->runWithModelEvents(() ==> $user->save());
    invariant(
        $enabled &&
            $trace->value ===
                vec['custom saving', 'custom saved', 'application saved'],
        'Selective removal preserves application listeners and scoped unset restores delivery',
    );
    $other = new EventUser($db, shape(
        'id' => 99,
        'name' => 'Other',
        'email' => 'other-selective@example.test',
    ));
    $otherSaved = await $other->save();
    invariant(
        $otherSaved && C\last($trace->value) === 'other model',
        'Removing a phase leaves other concrete models registered',
    );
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
    $child = await ChildObservedUser::create(
        shape(
            'id' => 20,
            'name' => 'Child',
            'email' => 'child-observer@example.org',
        ),
        $db,
    );
    $other = await ChildObservedUser::findOrFail(20, $db);
    invariant(
        $child is ChildObservedUser &&
            $child->trace ===
                vec['parent', 'child', 'other', 'manual', 'registered'] &&
            $other is ChildObservedUser &&
            ParentUserObserver::$registrations === 1,
        'Explicit registration boots discovered listeners first and repeated models do not duplicate them',
    );
    $parent = await DeclaredObserverUser::create(
        shape(
            'id' => 21,
            'name' => 'Parent',
            'email' => 'parent-observer@example.org',
        ),
        $db,
    );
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
    $retried = await RetriedObservedUser::create(
        shape(
            'id' => 22,
            'name' => 'Retry',
            'email' => 'retry-observer@example.org',
        ),
        $db,
    );
    invariant(
        $retried is RetriedObservedUser &&
            $retried->trace === vec['parent', 'retried'],
        'A boot retry does not duplicate listeners registered before the failure',
    );
    ChildObservedUser::flushEventListeners();
    $unobserved = await ChildObservedUser::create(
        shape(
            'id' => 23,
            'name' => 'Flushed',
            'email' => 'flush-observer@example.org',
        ),
        $db,
    );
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
    $saving->listen(async $event ==> {
        await \HH\Asio\later();
        $trace->value[] = 'custom saving';
        invariant(
            $event->model === $user,
            'The saving event carries the live model',
        );
        return $before->value;
    });
    $saved->listen(async $event ==> {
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
    $persisted = await Models\Users::findOrFail(4, $db);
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
        $row = await DispatchedEventUser::findOrFail(4, $tx);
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
        $persisted = await Models\Users::findOrFail(4, $db);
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

    $app = new Application();
    $app->get<Hacklar\ModelEvents>()
        ->dispatcher
        ->listen(async $event ==> {
            if ($event->event === 'saving') $trace->value[] = 'app saving';
        });
    $saving->listen(async $_ ==> Hacklar\EventDecision::allow());
    $handled = await $app->runWithModelEvents(() ==> $user->save());
    invariant(
        $handled && $trace->value === vec[],
        'A custom decision skips the application phase',
    );
    DispatchedEventUser::flushEventListeners();
    $fallback = await $app->runWithModelEvents(() ==> $user->save());
    invariant(
        $fallback && $trace->value === vec['app saving'],
        'Flushing exact and custom listeners preserves application-wide callbacks',
    );
}

async function dispatcher_event_decisions(): Awaitable<void> {
    $trace = new Ref<vec<string>>(vec[]);
    $events = new EventFake<string>($event ==> $event === 'intercepted');
    $events->listen(async $event ==> {
        $trace->value[] = $event;
    });
    $events->listen(async $_ ==> Hacklar\EventDecision::veto());
    $events->listen(async $_ ==> {
        $trace->value[] = 'skipped';
    });
    await $events->dispatch('intercepted');
    $fakeResponses = await $events->dispatch('intercepted');
    $fakeDecision = await $events->until('intercepted');
    $decision = await $events->until('ordinary');
    $responses = await $events->dispatch('ordinary');
    invariant(
        $fakeResponses is null &&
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

async function event_fake_assertions(): Awaitable<void> {
    $events = new EventFake<\Exception>();
    $events->assertNothingDispatched();
    $first = new \RuntimeException('first');
    await $events->dispatch($first);
    await $events->dispatch(new \RuntimeException('second'));
    await $events->dispatch(new \LogicException('logic'));
    $events->assertDispatched<\RuntimeException>();
    $events->assertDispatched<\LogicException>(
        $e ==> $e->getMessage() === 'logic',
    );
    $events->assertDispatchedTimes<\RuntimeException>(2);
    $events->assertDispatchedOnce<\LogicException>();
    $events->assertNotDispatched<\DomainException>();
    $events->assertNotDispatched<\RuntimeException>(
        $e ==> $e->getMessage() === 'third',
    );
    $failed = false;
    try {
        $events->assertNothingDispatched();
    } catch (\HH\InvariantException $_) {
        $failed = true;
    }
    invariant(
        $failed &&
            $events->hasDispatched<\LogicException>() &&
            !$events->hasDispatched<\DomainException>() &&
            $events->dispatched<\RuntimeException>(
                $e ==> $e->getMessage() === 'first',
            ) ===
                vec[$first] &&
            C\count($events->dispatchedEvents()) === 3,
        'Event fakes assert dispatched events by type',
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
    $persisted = (await Models\Users::find(1, $db)) as nonnull;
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
    $retrieved = (await EventUser::find(1, $db)) as nonnull;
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
    $savedBase = await Models\Users::create(
        shape(
            'id' => 2,
            'name' => 'Base instance',
            'email' => 'base@example.org',
        ),
        $db,
    );
    invariant($savedBase->exists, 'The base fixture was saved');
    EventUser::flushEventListeners();
    $events->value = vec[];
    $baseLookup = await Models\Users::find(2, $db);
    $childLookup = await EventUser::find(2, $db);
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
        return await EventUser::withoutEvents(() ==> EventUser::find(3, $db));
    });
    $normal = await EventUser::find(3, $db);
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
        $lookup = await EventUser::find(3, $db);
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
        shape('id' => 1, 'name' => 'Archive'),
        $db,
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
        shape('id' => 2, 'name' => 'Archive again'),
        $db,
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
