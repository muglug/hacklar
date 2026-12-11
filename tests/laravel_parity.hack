namespace Hacklar\Test;

use namespace HH\Lib\C;
use namespace Illuminate\{
    Auth,
    Cache,
    Container,
    Database,
    Events,
    Foundation,
    Http,
    Routing,
    Support,
    Validation,
};

final class ParityBroadcastEvent
    implements \Illuminate\Contracts\Broadcasting\ShouldBroadcast {
    public function broadcastOn(): vec<\Illuminate\Broadcasting\Channel> {
        return vec[new \Illuminate\Broadcasting\Channel('parity')];
    }
}

final class ParityFailingBroadcasts
    implements \Illuminate\Contracts\Broadcasting\Factory {
    public function connection(
        ?string $_name = null,
    ): \Illuminate\Contracts\Broadcasting\Broadcaster {
        return new \Illuminate\Broadcasting\Broadcasters\NullBroadcaster();
    }

    public async function queue(
        \Illuminate\Contracts\Broadcasting\ShouldBroadcast $_event,
        ?\Hacklar\Transaction $_transaction = null,
    ): Awaitable<void> {
        throw new \RuntimeException('Broadcast failed');
    }
}

final class ParityFormRequest extends Foundation\Http\FormRequest<string> {
    <<__Override>>
    protected function prepareForValidation(Http\Request $request): void {
        $request->form['stages'] = 'normalized';
    }

    <<__Override>>
    public async function authorize(Http\Request $request): Awaitable<bool> {
        invariant(
            ($request->form['stages'] ?? null) === 'normalized',
            'The authorization hook sees prepared data',
        );
        await \HH\Asio\later();
        $request->form['stages'] = 'authorized';
        return ($request->form['permission'] ?? null) === 'allow';
    }

    <<__Override>>
    protected function failedAuthorization(Http\Request $request): noreturn {
        if (($request->form['permission'] ?? null) === 'hide') {
            $error = (new Auth\Access\AuthorizationException())->asNotFound();
            invariant(
                $error->hasStatus(),
                'The denial has a custom HTTP status',
            );
            throw $error;
        }
        parent::failedAuthorization($request);
    }

    <<__Override>>
    public function validate(Http\Request $request): string {
        invariant(
            ($request->form['stages'] ?? null) === 'authorized',
            'Validation follows the async authorization hook',
        );
        $request->form['stages'] = 'validated';
        $name = $request->form['name'] ?? null;
        if (!($name is string)) {
            throw Validation\ValidationException::withMessages(
                dict['name' => 'required'],
            );
        }
        return $name;
    }

    <<__Override>>
    protected function failedValidation(
        Http\Request $request,
        Validation\ValidationException $error,
    ): noreturn {
        $request->form['stages'] = 'failed';
        parent::failedValidation($request, $error);
    }

    <<__Override>>
    protected function passedValidation(Http\Request $request): void {
        invariant(
            ($request->form['stages'] ?? null) === 'validated',
            'The success hook follows validation',
        );
        $request->form['stages'] = 'passed';
    }
}

async function form_request_parity(): Awaitable<void> {
    $app = Foundation\Application::configure()
        ->withRouting(($router, $_services) ==> {
            $router->postForm(
                '/form',
                new ParityFormRequest(),
                async ($request, $name) ==> new Http\Response(
                    (($request->form['stages'] ?? null) as string).':'.$name,
                    201,
                ),
            );
        })
        ->create();
    $valid = new Http\Request('POST', '/form');
    $valid->form = dict['permission' => 'allow', 'name' => 'Ada'];
    // Laravel answers a failed validation with JSON only when the client
    // expects JSON; otherwise it redirects back.
    $invalid = new Http\Request(
        'POST',
        '/form',
        '',
        dict['Accept' => 'application/json'],
    );
    $invalid->form = dict['permission' => 'allow'];
    $denied = new Http\Request('POST', '/form');
    $hidden = new Http\Request('POST', '/form');
    $hidden->form = dict['permission' => 'hide'];
    concurrent {
        $accepted = await $app->handle($valid);
        $validationError = await $app->handle($invalid);
        $forbidden = await $app->handle($denied);
        $notFound = await $app->handle($hidden);
    }
    invariant(
        $accepted->status === 201 &&
            $accepted->body === 'passed:Ada' &&
            $validationError->status === 422 &&
            ($invalid->form['stages'] ?? null) === 'failed' &&
            \HH\Lib\Str\contains(
                $validationError->body,
                '"name":["required"]',
            ) &&
            $forbidden->status === 403 &&
            ($denied->form['stages'] ?? null) === 'authorized' &&
            $notFound->status === 404 &&
            ($hidden->form['stages'] ?? null) === 'authorized',
        'A shared form request runs request-local hooks and dispatches only validated requests',
    );
}

final class ParityService {
    public function __construct(public string $value) {}
}

final class ProviderSteps {
    public vec<string> $steps = vec[];
}

final class ParityProvider extends Support\ServiceProvider {
    <<__Override>>
    public function register(): void {
        $log = $this->app->get<ProviderSteps>();
        $log->steps[] = 'register';
        $this->app->withServices(
            $services ==> $services->instance<ParityService>(
                new ParityService('provider service'),
            ),
        );
        $this->booting(() ==> {
            $log->steps[] = 'provider booting';
        });
        $this->booted(() ==> {
            $log->steps[] = 'provider booted';
        });
    }

    <<__Override>>
    public function boot(): void {
        $this->app->get<ProviderSteps>()->steps[] = 'provider boot';
    }
}

final class LateParityProvider extends Support\ServiceProvider {
    <<__Override>>
    public function register(): void {
        $this->app->get<ProviderSteps>()->steps[] = 'late register';
    }

    <<__Override>>
    public function boot(): void {
        $this->app->get<ProviderSteps>()->steps[] = 'late boot';
    }
}

async function service_provider_parity(): Awaitable<void> {
    $log = new ProviderSteps();
    $app = Foundation\Application::configure()->withProviders()
        ->withProviders(vec[ParityProvider::class, ParityProvider::class])
        ->withServices($services ==> $services->instance<ProviderSteps>($log))
        ->withRouting(($router, $services) ==> {
            $router->get(
                '/provider',
                async $_ ==> new Http\Response(
                    $services->get<ParityService>()->value,
                    200,
                ),
            );
        })
        ->create();
    invariant(
        !$app->isBooted() && $app->getProvider(ParityProvider::class) is null,
        'Creating an application leaves the configured providers ready for boot',
    );
    $app->booting($_ ==> {
        $log->steps[] = 'application booting';
    });
    $app->booted($_ ==> {
        $log->steps[] = 'application booted';
    });

    $first = await $app->handle(new Http\Request('GET', '/provider'));
    $second = await $app->handle(new Http\Request('GET', '/provider'));
    invariant(
        $first->body === 'provider service' &&
            $second->body === $first->body &&
            $app->isBooted() &&
            C\count($app->getProviders(Support\ServiceProvider::class)) === 1 &&
            $log->steps ===
                vec[
                    'register',
                    'application booting',
                    'provider booting',
                    'provider boot',
                    'provider booted',
                    'application booted',
                ],
        'Providers register before boot and are reused across requests',
    );

    $late = $app->register(LateParityProvider::class);
    $repeat = $app->register($late);
    $forced = $app->register(LateParityProvider::class, true);
    $app->booted($_ ==> {
        $log->steps[] = 'late callback';
    });
    invariant(
        \spl_object_hash($repeat) === \spl_object_hash($late) &&
            \spl_object_hash($forced) !== \spl_object_hash($late) &&
            C\count($app->getProviders(Support\ServiceProvider::class)) === 2 &&
            \HH\Lib\Vec\drop($log->steps, 6) ===
                vec[
                    'late register',
                    'late boot',
                    'late register',
                    'late boot',
                    'late callback',
                ],
        'Late providers boot immediately, and forced registration replaces the provider',
    );
}

async function application_builder_parity(): Awaitable<void> {
    $steps = new \HH\Lib\Ref<vec<string>>(vec[]);
    $builder = Foundation\Application::configure('/srv/larahack/');
    $builder->withServices($services ==> {
        $steps->value[] = 'services';
        $services->instance<ParityService>(new ParityService('configured'));
    })
        ->withRouting(($routes, $services) ==> {
            $steps->value[] = 'routes';
            invariant(
                $services->get<ParityService>()->value === 'configured',
                'Services are available during routing configuration',
            );
            $routes->get(
                '/configured',
                async $_ ==> new Http\Response(
                    $services->get<ParityService>()->value,
                    200,
                ),
            );
        })
        ->withMiddleware(async ($request, $next) ==> {
            $steps->value[] = 'first';
            return await $next($request);
        })
        ->withMiddleware(async ($request, $next) ==> {
            $steps->value[] = 'second';
            return await $next($request);
        });
    $app = $builder->create();
    invariant(
        $app->basePath() === '/srv/larahack' &&
            $app->basePath('/routes/web.hack') ===
                '/srv/larahack/routes/web.hack' &&
            \spl_object_hash($app) === \spl_object_hash($builder->create()),
        'The builder returns its original application with the configured base path',
    );
    $app->withServices(
        $services ==>
            $services->instance<ParityService>(new ParityService('rebound')),
    );
    $reply = await $app->handle(new Http\Request('GET', '/configured'));
    invariant(
        $reply->body === 'rebound' &&
            $steps->value === vec['services', 'routes', 'first', 'second'],
        'Create preserves middleware order and the live container without replaying configuration',
    );
    $environment = \HH\global_get('_ENV');
    $server = \HH\global_get('_SERVER');
    try {
        \HH\global_set('_ENV', dict['APP_BASE_PATH' => '/srv/default-app']);
        \HH\global_set('_SERVER', dict['APP_BASE_PATH' => '/srv/server-app']);
        invariant(
            Foundation\Application::configure()->create()->basePath() ===
                '/srv/default-app',
            'The environment takes precedence when inferring the base path',
        );
        \HH\global_set('_ENV', dict[]);
        invariant(
            Foundation\Application::configure()->create()->basePath() ===
                '/srv/server-app',
            'Server parameters supply the base path when the environment omits it',
        );
    } finally {
        \HH\global_set('_ENV', $environment);
        \HH\global_set('_SERVER', $server);
    }
}

async function route_objects_parity(): Awaitable<void> {
    $stackRouter = new Routing\Router();
    $definition = $stackRouter->named(
        \Hacklar\Method::GET,
        'stacked',
        '/stacked',
        async $_ ==> new Http\Response('action', 200),
        vec[async (Http\Request $request, \HackCompat\Handler $next) ==> {
            $response = await $next($request);
            $response->headers['X-Stack'] = 'applied';
            return $response;
        }],
    );
    $request = new Http\Request('GET', '/stacked');
    $direct = await $definition->run($request);
    $stacked = await $stackRouter->dispatch($request);
    invariant(
        $direct->body === 'action' &&
            $stacked->body === 'action' &&
            !isset($direct->headers['X-Stack']) &&
            ($stacked->headers['X-Stack'] ?? null) === 'applied',
        'The router runs middleware around the route action',
    );

    $router = new Routing\Router();
    $router->group(
        shape(
            'prefix' => '/items',
            'as' => 'items.',
            'middleware' => vec[async (
                Http\Request $request,
                \HackCompat\Handler $next,
            ) ==> {
                $route = $request->route() as nonnull;
                $item = $route->originalParameter('item', 'missing') as nonnull;
                $route->setParameter('item', 'bound-'.$item);
                return await $next($request);
            }],
        ),
        $group ==> {
            $group->get('/{item}', async $request ==> {
                $route = $request->route() as nonnull;
                await \HH\Asio\usleep(10000);
                return new Http\Response(
                    $route->parameter('item', 'missing') as string,
                    200,
                );
            })
                ->name('show');
        },
    );
    ($router->getRoutes()->getByName('items.show') as nonnull)->where(
        dict['item' => $item ==> $item !== 'excluded'],
    );
    $definition = $router->getRoutes()->getRoutes()[0];
    invariant(
        $definition->methods() ===
            vec[\Hacklar\Method::GET, \Hacklar\Method::HEAD] &&
            $definition->uri() === '/items/{item}' &&
            $definition->getName() === 'items.show' &&
            C\count($definition->gatherMiddleware()) === 1 &&
            $router->url('items.show', dict['item' => 'one']) === '/items/one',
        'Registered Route exposes method, URI, name and middleware with named URL generation',
    );
    $one = new Http\Request('GET', '/items/one');
    $two = new Http\Request('HEAD', '/items/two');
    concurrent {
        $first = await $router->dispatch($one);
        $second = await $router->dispatch($two);
    }
    $oneRoute = $one->route() as nonnull;
    $twoRoute = $two->route() as nonnull;
    invariant(
        $first->body === 'bound-one' &&
            // Symfony's prepare() sends no body for HEAD.
            $second->body === '' &&
            $oneRoute->originalParameters() === dict['item' => 'one'] &&
            $twoRoute->originalParameters() === dict['item' => 'two'] &&
            \spl_object_hash($definition) !== \spl_object_hash($oneRoute) &&
            \spl_object_hash($oneRoute) !== \spl_object_hash($twoRoute),
        'GET and HEAD bind distinct Route objects before middleware without changing the definition',
    );
    $two->method = 'OPTIONS';
    $options = await $router->dispatch($two);
    invariant(
        ($options->headers['Allow'] ?? '') === 'GET,HEAD' &&
            $two->route()?->methods() === vec[\Hacklar\Method::OPTIONS],
        'Synthetic OPTIONS attaches its own Route, as Laravel\'s getRouteForMethods does',
    );
    $modelRoute = $router->getModel(
        '/models/{id}',
        async $id ==> $id === 7 ? new ParityService('loaded') : null,
        async ($request, $model) ==> {
            $route = $request->route() as nonnull;
            $parameter = $route->parameter('id') as ParityService;
            invariant(
                \spl_object_hash($model) === \spl_object_hash($parameter) &&
                    $route->originalParameter('id') === '+7',
                'Model binding replaces the Route parameter and keeps the original path value',
            );
            return new Http\Response($model->value, 200);
        },
    );
    $reply = await $router->dispatch(new Http\Request('GET', '/models/+7'));
    invariant(
        $reply->body === 'loaded' && $modelRoute->uri() === '/models/{id}',
        'Model route invokes its typed action',
    );
    $router->fallback(async $request ==> {
        $route = $request->route() as nonnull;
        invariant($route->isFallback, 'Fallback attaches its matching Route');
        return new Http\Response(
            $route->originalParameter('fallbackPlaceholder') ?? '',
            200,
        );
    });
    $fallback = await $router->dispatch(new Http\Request('GET', '/other/path'));
    invariant(
        $fallback->body === 'other/path',
        'Fallback stays after ordinary routes and captures the original path',
    );
}

// A queued job with a model: a missing model fails it by default.
final class ParityMissingUserJob
    implements
        \Illuminate\Contracts\Queue\ShouldQueue,
        \HackCompat\Queue\Codable {
    use \TestJobCodecs\Hacklar\Test\ParityMissingUserJobCodec;

    public function __construct(public \App\Models\Users $user) {}
}

<<__EntryPoint>>
async function laravel_parity_tests(): Awaitable<void> {
    await application_builder_parity();
    await service_provider_parity();
    await route_objects_parity();
    await form_request_parity();
    $container = new Container\Container();
    $container->singleton<ParityService>($_ ==> new ParityService('first'));
    invariant(
        $container->get<ParityService>()->value === 'first',
        'Resolve the original singleton',
    );
    $container->singleton<ParityService>($_ ==> new ParityService('second'));
    invariant(
        $container->get<ParityService>()->value === 'second',
        'Rebinding discards the old singleton',
    );

    $router = new Routing\Router();
    $router->get('/users/create', async $_ ==> new Http\Response('get', 200));
    $router->addRoute(
        \Hacklar\Method::POST,
        '/users/{id}',
        async $r ==>
            new Http\Response($r->route()?->originalParameter('id') ?? '', 201),
    );
    $response =
        await $router->dispatch(new Http\Request('POST', '/users/create'));
    invariant(
        $response->status === 201 && $response->body === 'create',
        'Route matching considers the requested method before returning 405',
    );
    $options =
        await $router->dispatch(new Http\Request('OPTIONS', '/users/create'));
    invariant(
        $options->status === 200 &&
            ($options->headers['Allow'] ?? '') === 'GET,HEAD,POST',
        'Automatic OPTIONS lists matching registered methods',
    );
    $ordered = new Routing\Router();
    $ordered->get('/users/{id}', async $_ ==> new Http\Response('first', 200));
    $ordered->get(
        '/users/create',
        async $_ ==> new Http\Response('second', 200),
    );
    invariant(
        (
            await $ordered->dispatch(new Http\Request('GET', '/users/create'))
        )->body ===
            'first',
        'Route registration order is preserved',
    );

    $get = new Http\Request(
        'GET',
        '/',
        '',
        dict[],
        dict[],
        dict['filter' => dict['name' => 'Ada']],
    );
    invariant(
        ($get->input('filter')) === dict['name' => 'Ada'],
        'Query arrays are available as input',
    );
    $json = new Http\Request(
        'POST',
        '/',
        '{"name":"Body"}',
        dict['content-type' => 'application/json'],
        dict[],
        dict['name' => 'Query', 'page' => '2'],
    );
    invariant(
        $json->array() === dict['name' => 'Body', 'page' => '2'],
        'Body values take precedence over query values',
    );
    invariant(
        (
            new Http\Request(
                'POST',
                '/',
                'invalid',
                dict['content-type' => 'application/json'],
            )
        )->json() ===
            dict[],
        'Malformed JSON decodes to an empty input bag',
    );
    $validation = new Validation\Validator(null, dict[
        'integer' => '12',
        'number' => '1.5',
        'text' => '你好',
        'date' => 'February 29, 2024',
    ]);
    $validation->field('optional', vec[Validation\Validator::email()]);
    $validation->field('integer', vec[Validation\Validator::positiveInteger()]);
    $validation->field('number', vec[Validation\Validator::number(1, 2)]);
    $validation->field('text', vec[Validation\Validator::text(2)]);
    $validation->field('date', vec[Validation\Validator::date()]);
    $validation->check();

    $broadcasting = new \Illuminate\Container\Container();
    $broadcasting->instance<\Illuminate\Contracts\Broadcasting\Factory>(
        new ParityFailingBroadcasts(),
    );
    $events = new Events\Dispatcher<ParityBroadcastEvent>($broadcasting);
    $ordinary = new \HH\Lib\Ref(false);
    $events->listen(async $_ ==> {
        $ordinary->value = true;
    });
    try {
        await $events->dispatch(new ParityBroadcastEvent());
    } catch (\RuntimeException $_) {
    }
    invariant(!$ordinary->value, 'Broadcast failures stop listener dispatch');

    $db = await Database\Connectors\SQLiteConnector::open(':memory:');
    try {
        await Database\Migrations\Migrator::run($db, \App\migrations());
        await \App\Models\Users::insert(
            shape(
                'id' => 1,
                'name' => 'Original',
                'email' => 'parity@example.org',
            ),
            $db,
        );
        await $db->transaction(async $_tx ==> {
            await \App\Models\Users::query($db)->where(#id, 1)
                ->update(shape('score' => 7));
            try {
                await \App\Models\Users::insert(
                    shape(
                        'id' => 1,
                        'name' => 'Duplicate',
                        'email' => 'duplicate@example.org',
                    ),
                    $db,
                );
            } catch (\Exception $_) {
            }
            await $db->transaction(async $_nested ==> {
                await \App\Models\Users::query($db)->where(#id, 1)
                    ->update(shape('name' => 'Nested'));
            });
        });
        $user = await \App\Models\Users::find(1, $db);
        invariant(
            $user is nonnull &&
                $user->getAttribute(#score) === 7 &&
                $user->getAttribute(#name) === 'Nested',
            'Ambient queries, savepoints, and caught statement errors commit together',
        );
        $query = \App\Models\Users::query($db);
        $query->where(#id, 1);
        invariant(
            await $query->count() === 1,
            'Where mutates the query builder',
        );
        invariant(
            await \App\Models\Users::query($db)->update(shape('score' => 9)) ===
                1,
            'Unfiltered writes are allowed',
        );
        invariant(
            await \App\Models\Users::query($db)->delete() === 1,
            'Unfiltered deletes are allowed',
        );

        $cache = new Cache\Repository(new Cache\DatabaseStore($db, 'cache'));
        invariant(
            await $cache->put('mixed', dict['enabled' => true, 'count' => 2]),
            'Cache writes return success',
        );
        invariant(
            (await $cache->get('mixed')) ===
                dict['enabled' => true, 'count' => 2],
            'Cache values preserve their types',
        );
        await $cache->put('mixed', 'removed', 0);
        invariant(
            (await $cache->get('mixed', 'fallback')) === 'fallback',
            'A nonpositive TTL deletes the value',
        );
        await $cache->put('null', null, 60);
        invariant(
            !await $cache->add('null', 'replacement', 60),
            'Add does not replace a stored null',
        );
        invariant(
            (await $cache->increment('missing')) === false,
            'Database increments do not create missing keys',
        );

        $jobs = new \Hacklar\JobQueue($db);
        $job = ParityMissingUserJob::jobCodec();
        $jobs->manageTyped($job, async ($_attempt, $_user) ==> {
            invariant_violation('Missing model reached its handler');
        });
        $attempt = await $jobs->attempt(
            $job->name,
            $job->payload(new ParityMissingUserJob(new \App\Models\Users(
                $db,
                shape(
                    'id' => 99,
                    'name' => 'Gone',
                    'email' => 'gone@example.org',
                ),
            ))),
        );
        invariant(
            $attempt['status'] === \Hacklar\JobAttemptStatus::FAILED,
            'Missing queued models fail by default',
        );

        $clock = new \Hacklar\Clock('UTC', 119);
        $canonical = new Cache\RateLimiter(
            new Cache\Repository(new Cache\DatabaseStore($db, 'cache')),
            $clock,
        );
        invariant(
            await $canonical->hit('canonical') === 1,
            'Laravel hit returns the count',
        );
        $clock->advance(1);
        $hits = await $canonical->hit('canonical');
        $attempts = await $canonical->attempts('canonical');
        $available = await $canonical->availableIn('canonical');
        $limited = await $canonical->tooManyAttempts('canonical', 2);
        $remaining = await $canonical->remaining('canonical', 4);
        $retries = await $canonical->retriesLeft('canonical', 4);
        invariant(
            $hits === 2 &&
                $attempts === 2 &&
                $available === 59 &&
                $limited &&
                $remaining === 2 &&
                $retries === 2,
            'Canonical rate limits preserve the first-hit timer and expose attempts',
        );
        invariant(
            await $canonical->decrement('canonical', 60, 2) === 0,
            'Decrement returns the count',
        );
        invariant(
            await $canonical->resetAttempts('canonical'),
            'Reset returns cache deletion status',
        );
        invariant(
            await $canonical->availableIn('canonical') === 59,
            'Reset preserves the lockout timer',
        );
        await $canonical->clear('canonical');
        invariant(
            await $canonical->availableIn('canonical') === 0,
            'Clear removes the timer',
        );
        $executions = new \HH\Lib\Ref(0);
        $callback = async () ==> {
            $executions->value++;
            return null;
        };
        $accepted = await $canonical->attempt('callback', 1, $callback, 30);
        $rejected = await $canonical->attempt('callback', 1, $callback);
        invariant(
            $accepted === true &&
                $rejected === false &&
                $executions->value === 1,
            'Attempts preserve null success and skip callbacks after the limit',
        );
        await $canonical->increment('dates', new \DateInterval('PT60S'), 3);
        invariant(
            await $canonical->attempts('dates') === 3,
            'DateInterval decay accepts custom increments',
        );

        $count = new \HH\Lib\Ref(0);
        $clock = new \Hacklar\Clock('UTC', 120);
        $services = \Hacklar\Test\schedule_services(
            $db,
            $clock,
            new \Illuminate\Console\Application(),
        );
        $define = (bool $single) ==> {
            $schedule =
                new \Illuminate\Console\Scheduling\Schedule(null, $services);
            $event = $schedule->call(async () ==> {
                $count->value++;
            })
                ->name($single ? 'single' : 'default');
            if ($single) $event->onOneServer();
            return $schedule;
        };
        await \Hacklar\Test\run_schedule($define(false), $services);
        await \Hacklar\Test\run_schedule($define(false), $services);
        invariant(
            $count->value === 2,
            'Separate scheduler invocations run by default',
        );
        await \Hacklar\Test\run_schedule($define(true), $services);
        await \Hacklar\Test\run_schedule($define(true), $services);
        invariant(
            $count->value === 3,
            'Single-server scheduling requires an explicit opt-in',
        );
    } finally {
        await $db->close();
    }
    echo "PHP Laravel parity regressions passed\n";
}
