namespace Hacklar\Test;

use namespace HH\Lib\{C, Str};

use type App\Models\{NoteLinks, Posts, Users, UsersFields, UsersRelations};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\{
    Builder,
    JsonEncodingException,
    ModelNotFoundException,
};
use type Illuminate\Database\{
    ConnectionResolver,
    DatabaseManager,
    MultipleRecordsFoundException,
    RecordsNotFoundException,
};
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Exceptions\Handler;
use type Illuminate\Http\{Request, Response};
use type Hacklar\{Comparison, Executor, Method, RouteModelBinding, Sql};

final class LookupUser extends Users {}

function model_lookup_exception_metadata(): void {
    $missing = (new ModelNotFoundException())->setModel(nameof Users, 15);
    invariant(
        $missing->getModel() === nameof Users &&
            $missing->getIds() === vec[15] &&
            $missing->getMessage() ===
                'No query results for model ['.nameof Users.'] 15',
        'A missing model reports its class name and a single identifier',
    );
    $missing = $missing->setModel(nameof Posts, vec[2, 'published', 1.25]);
    invariant(
        $missing->getModel() === nameof Posts &&
            $missing->getIds() === vec[2, 'published', 1.25] &&
            $missing->getMessage() ===
                'No query results for model ['.
                nameof Posts.
                '] 2, published, 1.25',
        'Setting a missing model replaces the ordered identifiers and message',
    );
    $previous = new \Exception('source');
    $multiple = new MultipleRecordsFoundException(7, 22, $previous);
    invariant(
        $multiple->count === 7 &&
            $multiple->getCount() === 7 &&
            $multiple->getMessage() === '7 records were found.' &&
            $multiple->getCode() === 22 &&
            $multiple->getPrevious() === $previous,
        'The cardinality exception preserves its count and exception metadata',
    );
}

async function model_lookup_queries(Executor $db): Awaitable<void> {
    LookupUser::addGlobalScope(
        'visible',
        (Builder<UsersFields, Users, UsersRelations> $query) ==> {
            $query->where(#score, 0, Comparison::GT);
        },
    );
    $first = await LookupUser::query($db)->orderBy(#id)->firstOrFail();
    $offsetFirst = await LookupUser::query($db)
        ->orderBy(#id)
        ->limit(10)
        ->offset(1)
        ->firstOrFail();
    $only = await LookupUser::query($db)->where(#score, 20)->sole();
    $offsetOnly = await LookupUser::query($db)
        ->orderBy(#id)
        ->limit(10)
        ->offset(2)
        ->sole();
    invariant(
        $first is LookupUser &&
            $first->id === 2 &&
            $offsetFirst->id === 3 &&
            $only->id === 4 &&
            $offsetOnly->id === 4,
        'First and sole lookups hydrate typed models with scope and offset',
    );

    try {
        await LookupUser::query($db)->where(#score, 0)->firstOrFail();
        invariant_violation('A scoped firstOrFail miss must throw');
    } catch (RecordsNotFoundException $error) {
        invariant(
            $error is ModelNotFoundException &&
                $error->getModel() === nameof LookupUser &&
                $error->getIds() === vec[] &&
                $error->getMessage() ===
                    'No query results for model ['.nameof LookupUser.'].',
            'A missing model reports its concrete subclass without assumed IDs',
        );
    }

    try {
        await LookupUser::query($db)->orderBy(#id)
            ->limit(10)
            ->offset(3)
            ->sole();
        invariant_violation('Sole must fail if no row follows the offset');
    } catch (ModelNotFoundException $error) {
        invariant(
            $error->getModel() === nameof LookupUser,
            'A zero-row sole lookup reports the affected model',
        );
    }

    try {
        await LookupUser::query($db)->orderBy(#id)->limit(1)->sole();
        invariant_violation('Sole must fail if at least two rows match');
    } catch (MultipleRecordsFoundException $error) {
        invariant(
            $error->getCount() === 2,
            'Sole fetches only the two rows needed to identify ambiguity',
        );
    }
}

async function model_find_or_fail(Executor $db): Awaitable<void> {
    $found = await LookupUser::findOrFail(4, $db);
    invariant(
        $found is LookupUser && $found->exists && $found->id === 4,
        'The static lookup attaches the concrete model',
    );
    try {
        await LookupUser::findOrFail(1, $db);
        invariant_violation('The static lookup must honor model scopes');
    } catch (ModelNotFoundException $error) {
        invariant(
            $error->getModel() === nameof LookupUser &&
                $error->getIds() === vec[1],
            'A scoped-out key appears in the lookup error',
        );
    }
    try {
        await Users::query($db)->where(#score, 20)->findOrFail(2);
        invariant_violation('The query lookup must honor existing predicates');
    } catch (ModelNotFoundException $error) {
        invariant(
            $error->getModel() === nameof Users && $error->getIds() === vec[2],
            'A query constraint can exclude an existing primary key',
        );
    }

    await NoteLinks::insert(
        shape('note_id' => 7, 'linked_type' => '007', 'linked_id' => 11),
        $db,
    );
    $link = await NoteLinks::findOrFail(7, '007', 11, $db);
    invariant(
        $link->exists &&
            $link->linked_type === '007' &&
            $link->linked_id === 11,
        'A composite lookup preserves the typed string component',
    );
    try {
        await NoteLinks::query($db)->findOrFail(7, '007', 12);
        invariant_violation('A missing composite key must fail');
    } catch (ModelNotFoundException $error) {
        invariant(
            $error->getModel() === nameof NoteLinks &&
                $error->getIds() === vec[7, '007', 12] &&
                $error->getMessage() ===
                    'No query results for model ['.
                    nameof NoteLinks.
                    '] 7, 007, 12',
            'The missing key keeps every component in primary-key order',
        );
    }
}

async function model_lookup_relations(Executor $db): Awaitable<void> {
    $parent = await Users::query($db)->where(#id, 1)->firstOrFail();
    $relation = $parent->posts();
    $first = await $relation->firstOrFail();
    invariant(
        $first->user_id === 1,
        'Relation lookup preserves its constraint',
    );
    try {
        await $relation->sole();
        invariant_violation('Multiple related rows must fail sole');
    } catch (MultipleRecordsFoundException $error) {
        invariant($error->getCount() === 2, 'Relation sole checks ambiguity');
    }
    $relation->getQuery()->orderBy(#id)->limit(10)->offset(1);
    $only = await $relation->sole();
    $author = await $only->author()->sole();
    invariant(
        $only->id === 12 && $author->id === 1,
        'Relation sole preserves offset and returns attached related models',
    );

    $empty = await Users::query($db)->where(#id, 2)->firstOrFail();
    try {
        await $empty->posts()->sole();
        invariant_violation('An empty relation must fail sole');
    } catch (ModelNotFoundException $error) {
        invariant(
            $error->getModel() === nameof Posts,
            'An empty relation names the related model',
        );
    }
}

async function model_lookup_http(Executor $db): Awaitable<void> {
    $app = Application::configure()
        ->withRouting(($router, $_services) ==> {
            $router->get(
                '/api/lookup/{kind}',
                async $request ==> {
                    $lookup = $request->path === '/api/lookup/missing'
                        ? Users::query($db)->where(#id, 99)->firstOrFail()
                        : Users::query($db)->sole();
                    $model = await $lookup;
                    return new Response($model->name, 200);
                },
            );
        })
        ->create();
    $json = dict['Accept' => 'application/json'];
    $missing = await $app->handle(
        new Request('GET', '/api/lookup/missing', '', $json),
    );
    $ambiguous = await $app->handle(
        new Request('GET', '/api/lookup/ambiguous', '', $json),
    );
    $generic = (new Handler())->handle(
        new Request('GET', '/api/lookup/missing', '', $json),
        new RecordsNotFoundException('Internal details'),
    );
    invariant(
        $missing->status === 404 &&
            $missing->body ===
                Response::json(dict[
                    'message' =>
                        'No query results for model ['.nameof Users.'].',
                ])->body &&
            $generic->status === 404 &&
            $generic->body === '{"message":"Not found."}' &&
            $ambiguous->status === 500 &&
            $ambiguous->body === '{"message":"Server Error"}',
        'Missing records render 404 while multiple matches remain server errors',
    );
}

async function model_lookup_route_bindings(Executor $db): Awaitable<void> {
    $users = RouteModelBinding::forModel<Users>(
        async (string $key, ?string $field): Awaitable<?Users> ==> {
            if ($field === 'email')
                return await Users::query($db)->where(#email, $key)->first();
            invariant(
                $field is null,
                'User binding uses its default or email field',
            );
            $id = \filter_var($key, \FILTER_VALIDATE_INT);
            if (!($id is int)) return null;
            return await Users::find($id, $db);
        },
    );
    $posts = RouteModelBinding::forChild<Users, Posts>(
        async (string $key, ?string $field): Awaitable<?Posts> ==> {
            if ($field === 'title')
                return await Posts::query($db)->where(#title, $key)->first();
            $id = \filter_var($key, \FILTER_VALIDATE_INT);
            if (!($id is int)) return null;
            return await Posts::find($id, $db);
        },
        async (
            Users $user,
            string $key,
            ?string $field,
        ): Awaitable<?Posts> ==> {
            $query = $user->posts()->getQuery();
            if ($field === 'title')
                return await $query->where(#title, $key)->first();
            $id = \filter_var($key, \FILTER_VALIDATE_INT);
            if (!($id is int)) return null;
            return await $query->find($id);
        },
    );
    // Registration order is deliberately opposite to the order in the URI.
    $bindings = dict['post' => $posts, 'user' => $users];
    $handler = async (Request $request): Awaitable<Response> ==> {
        $route = $request->route() as nonnull;
        $user = $route->parameter('user') as Users;
        $post = $route->parameter('post') as Posts;
        $userKey = $route->bindingFieldFor('user') === 'email'
            ? $user->email
            : (string)$user->id;
        invariant(
            $route->parentOfParameter('post') === $user &&
                $route->parentOfParameter('user') is null &&
                $route->originalParameter('user') === $userKey,
            'The request route retains both the parent model and original key',
        );
        return new Response(
            $post->title.':'.($route->originalParameter('post') as nonnull),
            200,
        );
    };
    $missing = async (
        Request $request,
        ModelNotFoundException $error,
    ): Awaitable<Response> ==> {
        $route = $request->route() as nonnull;
        $model = $error->getModel();
        $parameter = $model === nameof Posts ? 'post' : 'user';
        invariant(
            $error->getIds() === vec[$route->originalParameter($parameter)],
            'The missing handler receives the model class and original decoded key',
        );
        return new Response($parameter.' missing', 410);
    };
    $app = Application::configure()
        ->withRouting(($router, $_services) ==> {
            $router->pendingApiResource('users.posts', null, shape(
                'index' => async ($_request) ==> new Response('index', 200),
                'show' => $handler,
            ))
                ->only(vec['index', 'show'])
                ->parameters(dict['users' => 'user', 'posts' => 'post'])
                ->bindModels($bindings)
                ->scoped(dict['post' => 'title'])
                ->missing($missing)
                ->middleware(async ($request, $next) ==> {
                    if ($request->header('x-deny') === 'yes')
                        return new Response('blocked before binding', 403);
                    $response = await $next($request);
                    $response->headers['X-Resource-Middleware'] = 'visited';
                    return $response;
                })
                ->register();
            $router->get('/api/force/{user}/{post}', $handler)
                ->bindModels($bindings)
                ->scopeBindings()
                ->name('route.forceBinding');
            $router->get('/api/global/{user}/{post}', $handler)
                ->bindModels($bindings)
                ->setBindingFields(dict['post' => 'title'])
                ->withoutScopedBindings()
                ->name('route.globalBinding');
            invariant(
                $router->url(
                    'route.globalBinding',
                    dict['user' => '1', 'post' => 'Other'],
                ) ===
                    '/api/global/1/Other',
                'Binding fields leave named-route parameters unchanged',
            );
            $router->group(
                shape('prefix' => '/api/inline/{user:email}', 'as' => 'inline.'),
                $group ==> {
                    $required = $group->named(Method::GET, 'show', '/posts/{post:title}', $handler)
                        ->bindModels($bindings);
                    $optional = $group->named(
                        Method::GET,
                        'optional',
                        '/optional/{post:title?}',
                        async (Request $request) ==> {
                            $route = $request->route() as nonnull;
                            $user = $route->parameter('user') as Users;
                            $post = $route->parameter('post');
                            return new Response(
                                $user->name.':'.($post is Posts ? $post->title : 'list'),
                                200,
                            );
                        },
                    )
                        ->bindModels($bindings);
                    ($group->getRoutes()->getByName('inline.optional') as nonnull)->where(dict['post' => $value ==> $value !== 'Second']);
                    $wildcard = $group->named(Method::GET, 'files', '/files/{tail...}', async (Request $request) ==> {
                        $route = $request->route() as nonnull;
                        return new Response($route->originalParameter('tail') ?? '', 200);
                    });
                    invariant(
                        $required->uri() === '/api/inline/{user}/posts/{post}' &&
                            $required->parameterNames() === vec['user', 'post'] &&
                            $optional->uri() === '/api/inline/{user}/optional/{post?}' &&
                            $optional->bindingFields() === dict['user' => 'email', 'post' => 'title'] &&
                            $wildcard->uri() === '/api/inline/{user}/files/{tail...}' &&
                            $group->url('inline.show', dict[
                                'user' => 'user4@example.org',
                                'post' => 'A / B?',
                            ]) ===
                                '/api/inline/user4%40example.org/posts/A%20%2F%20B%3F' &&
                            $group->url('inline.optional', dict['user' => 'user1@example.org']) ===
                                '/api/inline/user1%40example.org/optional' &&
                            $group->url('inline.files', dict[
                                'user' => 'user1@example.org',
                                'tail' => 'reports/Q 1',
                            ]) ===
                                '/api/inline/user1%40example.org/files/reports/Q%201',
                        'Inline binding fields are independent of the named URI and wildcard segments',
                    );
                },
            );
            $router->pendingApiResource('stories', '/api/stories/{user:email}', shape(
                'show' => $handler,
            ))
                ->only('show')
                ->parameters(dict['stories' => 'post'])
                ->bindModels($bindings)
                ->scoped(dict['post' => 'title'])
                ->register();
            $router->named(
                Method::GET,
                'inline.replaced',
                '/api/replace/{post}',
                async ($_request) ==> new Response('old route', 200),
            );
            $replacement = $router->get('/api/replace/{post:title}', async (
                Request $request,
            ) ==> {
                $route = $request->route() as nonnull;
                return new Response(($route->parameter('post') as Posts)->title, 200);
            })
                ->bindModels(dict['post' => $posts]);
            invariant(
                $replacement->getName() === 'inline.replaced' &&
                    $router->url('inline.replaced', dict['post' => 'First']) === '/api/replace/First',
                'Equivalent normalized URIs replace earlier registrations and retain their names',
            );
            $router->get('/api/no-child-resolver/{user}/{post}', $handler)
                ->bindModels(dict[
                    'post' => RouteModelBinding::forModel<Posts>(async (
                        string $key,
                        ?string $_field,
                    ) ==> {
                        $id = \filter_var($key, \FILTER_VALIDATE_INT);
                        if (!($id is int)) return null;
                        return await Posts::find($id, $db);
                    }),
                    'user' => $users,
                ])
                ->scopeBindings()
                ->name('route.unconfiguredBinding');
            $router->get('/api/handler-failure/{user}', async ($_request) ==> {
                throw
                    (new ModelNotFoundException())->setModel(nameof Posts, 999);
            })
                ->bindModels(dict['user' => $users])
                ->missing($missing);
            $router->pendingApiResource('users.articles', null, shape(
                'show' => async (Request $request) ==> {
                    $route = $request->route() as nonnull;
                    $post = $route->parameter('post') as Posts;
                    invariant(
                        $route->bindingFields() === dict['post' => null] &&
                            $route->parentOfParameter('post') is null,
                        'Shallow members keep only their own binding metadata',
                    );
                    return new Response($post->title, 200);
                },
            ))
                ->only('show')
                ->parameters(dict['users' => 'user', 'articles' => 'post'])
                ->bindModels($bindings)
                ->scoped()
                ->shallow()
                ->register();
        })
        ->create();

    foreach (
        vec[
            tuple('/users/1/posts/%46irst', 200, 'First:First'),
            tuple('/users/3/posts/Other', 200, 'Other:Other'),
            tuple('/users/1/posts/Other', 410, 'post missing'),
            tuple('/users/9/posts/First', 410, 'user missing'),
            tuple('/users/9/posts', 404, null),
            tuple('/api/force/1/11', 200, 'First:11'),
            tuple('/api/force/1/13', 404, null),
            tuple('/api/global/1/Other', 200, 'Other:Other'),
            tuple(
                '/api/inline/user4%40example.org/posts/A%20%2F%20B%3F',
                200,
                'A / B?:A / B?',
            ),
            tuple('/api/inline/user1%40example.org/posts/Other', 404, null),
            tuple(
                '/api/inline/user1%40example.org/optional',
                200,
                'User 1:list',
            ),
            tuple(
                '/api/inline/user1%40example.org/optional/First',
                200,
                'User 1:First',
            ),
            tuple('/api/inline/user1%40example.org/optional/Second', 404, null),
            tuple(
                '/api/inline/user1%40example.org/files/reports/Q%201',
                200,
                'reports/Q 1',
            ),
            tuple('/api/stories/user3%40example.org/Other', 200, 'Other:Other'),
            tuple('/api/replace/First', 200, 'First'),
            tuple('/api/no-child-resolver/1/13', 500, null),
            tuple('/api/handler-failure/1', 404, null),
            tuple('/articles/13', 200, 'Other'),
        ] as list($path, $status, $body)
    ) {
        $result = await $app->handle(new Request('GET', $path));
        invariant(
            $result->status === $status &&
                ($body is null || $result->body === $body),
            'Model route binding mismatch at %s',
            $path,
        );
        if ($status === 410)
            invariant(
                ($result->headers['X-Resource-Middleware'] ?? null) ===
                    'visited',
                'A binding failure handled by the route returns through its middleware',
            );
    }
    $blocked = await $app->handle(
        new Request('GET', '/users/9/posts/First', '', dict['X-Deny' => 'yes']),
    );
    invariant(
        $blocked->status === 403 && $blocked->body === 'blocked before binding',
        'Existing short-circuiting route middleware runs before model callbacks',
    );
}

async function model_static_queries(Executor $db): Awaitable<void> {
    $resolver = new ConnectionResolver(dict['primary' => $db]);
    $resolver->setDefaultConnection('primary');
    invariant(
        $resolver->hasConnection('primary') &&
            !$resolver->hasConnection('other') &&
            $resolver->getDefaultConnection() === 'primary',
        'The resolver names its connections',
    );
    $resolver->addConnection('other', $db);
    invariant($resolver->hasConnection('other'), 'addConnection');
    $missing = false;
    try {
        $resolver->connection('absent');
    } catch (\InvalidArgumentException $_) {
        $missing = true;
    }
    invariant($missing, 'Unknown connections are rejected');

    $manager = new DatabaseManager();
    invariant($manager->getDefaultConnection() === '', 'No default yet');
    $manager->setDefaultConnection('mysql');
    invariant(
        $manager->getDefaultConnection() === 'mysql',
        'setDefaultConnection',
    );
    $managed = new DatabaseManager();
    $managed->add(
        'main',
        await \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:'),
        null,
    );
    $managed->add(
        'side',
        await \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:'),
        await \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:'),
    );
    $inside = await $managed->usingConnection(
        'side',
        async () ==> $managed->getDefaultConnection(),
    );
    invariant(
        $inside === 'side' &&
            $managed->getDefaultConnection() === 'main' &&
            C\count($managed->getConnections()) === 2 &&
            $managed->supportedDrivers() === vec['sqlite', 'mysql'] &&
            $managed->availableDrivers() === $managed->supportedDrivers(),
        'usingConnection swaps the default for the callback',
    );
    await $managed->disconnect('side');
    await $managed->purge('side');
    await $managed->purge();
    invariant(
        C\count($managed->getConnections()) === 0,
        'Purged connections are forgotten',
    );

    Users::setConnectionResolver($resolver);
    try {
        invariant(
            Users::getConnectionResolver() is nonnull,
            'getConnectionResolver',
        );
        invariant(
            await Users::where(#score, 10)->orderBy(#id)->pluck(#id) ===
                vec[2, 3],
            'Static where starts a query on the resolved connection',
        );
        invariant(await Users::count() === 4, 'Static count');
        $last = await Users::orderByDesc(#id)->first();
        invariant($last?->getKey() === 4, 'Static orderByDesc');
        $user = await Users::findOrFail(1, $db);
        invariant($user->getConnectionName() === null, 'No connection name');
        invariant(
            $user->setConnection('other')->getConnectionName() === 'other',
            'setConnection names the connection',
        );
    } finally {
        Users::unsetConnectionResolver();
    }
    $unresolved = false;
    try {
        await Users::count();
    } catch (\LogicException $_) {
        $unresolved = true;
    }
    invariant($unresolved, 'Static queries need a resolver');
}

// Models are UrlRoutable, as Laravel's are.
function url_routable_key(
    \Illuminate\Contracts\Routing\UrlRoutable $model,
): (string, mixed) {
    return tuple($model->getRouteKeyName(), $model->getRouteKey());
}

async function model_identity(Executor $db): Awaitable<void> {
    $user = await Users::findOrFail(1, $db);
    $again = await Users::findOrFail(1, $db);
    $other = await Users::findOrFail(2, $db);
    invariant(
        $user->getKeyName() === 'id' &&
            $user->getKey() === 1 &&
            $user->getQualifiedKeyName() === 'users.id' &&
            $user->getRouteKeyName() === 'id' &&
            $user->getRouteKey() === 1 &&
            url_routable_key($user) === tuple('id', 1) &&
            $user->getForeignKey() === 'users_id',
        'Models report their key names and values',
    );
    invariant(
        $user->getKeyType() === 'int' &&
            $user->setKeyType('string')->getKeyType() === 'string' &&
            $user->getIncrementing() &&
            !$user->setIncrementing(false)->getIncrementing(),
        'Key type and incrementing are configurable',
    );
    invariant(
        $user->is($again) &&
            $user->isNot($other) &&
            $user->isNot(null) &&
            !(new Users($db))->is(new Users($db)),
        'is() compares stored rows by key, table and connection',
    );
    $decoded = \json_decode($user->toJson(), true) as dict<_, _>;
    invariant(
        idx($decoded, 'id') === 1 &&
            idx($decoded, 'name') === 'User 1' &&
            Str\contains($user->toPrettyJson(\JSON_UNESCAPED_SLASHES), "\n") &&
            $user->jsonSerialize() === $user->toArray(),
        'Models serialize to JSON',
    );
    $composite = false;
    try {
        (new NoteLinks($db))->getKeyName();
    } catch (\LogicException $_) {
        $composite = true;
    }
    invariant($composite, 'Composite-key models have no single key name');
    $attribute =
        JsonEncodingException::forAttribute(nameof Users, 'bio', 'bad');
    invariant(
        $attribute->getMessage() ===
            'Unable to encode attribute [bio] for model ['.
            nameof Users.
            '] to JSON: bad.',
        'JSON attribute encoding errors name the attribute and model',
    );

    $replicated = new \HH\Lib\Ref(0);
    Users::replicating($_model ==> {
        $replicated->value++;
        return null;
    });
    try {
        $copy = await $user->replicate(vec['bio']);
    } finally {
        Users::forgetModelEventListeners('replicating');
    }
    invariant(
        $replicated->value === 1 &&
            $copy->getKey() === null &&
            !$copy->exists &&
            $copy->getAttribute(#name) === 'User 1',
        'replicate() copies attributes without the key',
    );
    $partial = $user->replicateQuietly(vec['email']);
    invariant(
        !C\contains_key($partial->getAttributes(), 'email') &&
            C\contains_key($partial->getAttributes(), 'bio'),
        'replicateQuietly() skips the excepted attributes',
    );

    invariant(await $other->updateOrFail(shape('score' => 15)), 'updateOrFail');
    $reloaded = await Users::findOrFail(2, $db);
    invariant($reloaded->getAttribute(#score) === 15, 'updateOrFail writes');
    $created = new Users($db, shape(
        'id' => 9,
        'name' => 'Nine',
        'email' => 'nine@example.org',
    ));
    invariant(
        await $created->deleteOrFail() === false,
        'deleteOrFail skips unsaved models',
    );
    invariant(await $created->saveOrFail(), 'saveOrFail');
    invariant(await $created->deleteOrFail() === true, 'deleteOrFail');
    invariant(
        await Users::find(9, $db) is null,
        'deleteOrFail removes the row',
    );
}

async function model_query_creation(Executor $db): Awaitable<void> {
    $made = Posts::query($db)->make(
        shape('id' => 500, 'user_id' => 1, 'title' => 'Made'),
    );
    $created = await Posts::query($db)->create(
        shape('id' => 501, 'user_id' => 1, 'title' => 'Created'),
    );
    invariant(
        !$made->exists && $created->exists && $made->title === 'Made',
        'make builds and create saves a model',
    );
    $found = await Posts::query($db)->findOrNew(501);
    $fresh = await Posts::query($db)->findOrNew(502);
    $fallback = await Posts::query($db)->findOr(502, async () ==> $made);
    $hit = await Posts::query($db)->findOr(501, async () ==> $made);
    $many = await Posts::query($db)->findMany(vec[501, 999]);
    invariant(
        $found->exists &&
            !$fresh->exists &&
            $fallback === $made &&
            $hit->id === 501 &&
            C\count($many) === 1,
        'findOrNew, findOr and findMany',
    );
    $existing = await Posts::query($db)->firstOrNew(
        shape('id' => 501, 'user_id' => 1, 'title' => 'Created'),
        shape('title' => 'Ignored'),
    );
    $new = await Posts::query($db)->firstOrNew(
        shape('id' => 503, 'user_id' => 1, 'title' => 'New'),
        shape('rating' => 2.5),
    );
    invariant(
        $existing->exists &&
            $existing->title === 'Created' &&
            !$new->exists &&
            $new->rating === 2.5,
        'firstOrNew finds a match or fills a new model',
    );
    $first = await Posts::query($db)->firstOrCreate(
        shape('id' => 504, 'user_id' => 1, 'title' => 'Once'),
        shape('rating' => 1.0),
    );
    $again = await Posts::query($db)->firstOrCreate(
        shape('id' => 504, 'user_id' => 1, 'title' => 'Once'),
    );
    $updated = await Posts::query($db)->updateOrCreate(
        shape('id' => 504, 'user_id' => 1, 'title' => 'Once'),
        shape('rating' => 4.0),
    );
    $inserted = await Posts::query($db)->updateOrCreate(
        shape('id' => 505, 'user_id' => 1, 'title' => 'Upserted'),
        shape('rating' => 3.0),
    );
    $stored = await Posts::query($db)->findOrFail(504);
    invariant(
        $first->exists &&
            $again->id === 504 &&
            $updated->rating === 4.0 &&
            $stored->rating === 4.0 &&
            $inserted->exists &&
            $inserted->rating === 3.0,
        'firstOrCreate and updateOrCreate write once',
    );
}

async function model_attribute_helpers(Executor $db): Awaitable<void> {
    $user = await Users::create(
        shape(
            'id' => 700,
            'name' => 'Counter',
            'email' => 'counter@example.test',
        ),
        $db,
    );
    $up = await $user->increment(#score, 5);
    $down = await $user->decrement(#score);
    $quiet = await $user->incrementQuietly(#score, 2);
    $quietDown = await $user->decrementQuietly(#score, 3);
    $stored = await Users::query($db)->findOrFail(700);
    invariant(
        $up === 1 &&
            $down === 1 &&
            $quiet === 1 &&
            $quietDown === 1 &&
            $user->score === 3 &&
            $stored->score === 3 &&
            !$user->isDirty(),
        'Model increments update the row and the instance',
    );
    $each = await Users::query($db)
        ->whereKey(700)
        ->incrementEach(vec[tuple(UsersFields::score, 10)]);
    $eachDown = await Users::query($db)
        ->whereKey(700)
        ->decrementEach(vec[tuple(UsersFields::score, 4)]);
    $afterEach = await Users::query($db)->findOrFail(700);
    invariant(
        $each === 1 &&
            $eachDown === 1 &&
            $afterEach->score === 9 &&
            C\contains(Users::query($db)->getColumns(), 'score'),
        'incrementEach and decrementEach adjust several columns at once',
    );
    $stored = await Users::query($db)->findOrFail(700);
    $up = await $stored->incrementEach(vec[tuple(UsersFields::score, 5)]);
    $down = await $stored->decrementEach(vec[tuple(UsersFields::score, 2)]);
    $quietUp =
        await $stored->incrementEachQuietly(vec[tuple(UsersFields::score, 1)]);
    $quietDown =
        await $stored->decrementEachQuietly(vec[tuple(UsersFields::score, 4)]);
    invariant(
        $up === 1 &&
            $down === 1 &&
            $quietUp === 1 &&
            $quietDown === 1 &&
            $stored->score === 9 &&
            !$stored->isDirty(),
        'Model incrementEach updates the row and the instance',
    );
    // Laravel's $extra: the other columns are set on the row and the
    // instance in the same UPDATE.
    $extraUp = await $stored->increment(#score, 2, shape('name' => 'Extra'));
    $extraDown = await $stored->decrementEach(
        vec[tuple(UsersFields::score, 2)],
        shape('name' => 'Counter'),
    );
    $renamed = await Users::query($db)->findOrFail(700);
    invariant(
        $extraUp === 1 &&
            $extraDown === 1 &&
            $stored->name === 'Counter' &&
            $renamed->name === 'Counter' &&
            $renamed->score === 9 &&
            !$stored->isDirty(),
        'Model increments write the extra columns',
    );
    $sole = await Users::query($db)->findSole(700);
    \ob_start();
    $dumped = Users::query($db)->where(#score, 9)->dump()->dumpRawSql();
    $output = (string)\ob_get_clean();
    invariant(
        $sole->score === 9 &&
            Users::query($db)->qualifyColumns(vec[UsersFields::score]) ===
                vec['users.score'] &&
            Str\contains($output, 'score') &&
            Str\contains($output, '9') &&
            $dumped->getLimit() is null,
        'findSole, qualifyColumns and query dumps',
    );
    $user->setAttribute(#name, 'Renamed');
    $dirty = $user->isDirty();
    $user->syncOriginalAttribute('name')->syncOriginalAttributes(vec['bio']);
    invariant(
        $dirty &&
            !$user->isDirty() &&
            idx($user->getRawOriginal(), 'name') === 'Renamed',
        'syncOriginalAttribute marks one attribute clean',
    );
    invariant(
        $user->setDateFormat('Y-m-d')->getDateFormat() === 'Y-m-d' &&
            $user->getDates() === vec[] &&
            $user->mergeCasts(dict['bio' => 'datetime'])
                ->hasCast('bio', vec['datetime']) &&
            $user->hasAttribute('name') &&
            !$user->hasAttribute('nope'),
        'Date and attribute checks',
    );
    $user->setRelation(#posts, vec[]);
    $copy = $user->withoutRelation(#posts);
    invariant(
        $user->relationLoaded(#posts) &&
            !$copy->relationLoaded(#posts) &&
            $user->isRelation('posts') &&
            !$user->isRelation('name'),
        'withoutRelation and isRelation',
    );
    $user->setAttribute(#name, 'Changed');
    invariant(
        $user->getOriginal(#name) === 'Renamed' &&
            $user->getAttributeValue(#name) === 'Changed' &&
            $user->only('name', 'missing') ===
                dict['name' => 'Changed', 'missing' => null] &&
            !C\contains_key($user->except('name'), 'name') &&
            C\contains_key($user->except('name'), 'email') &&
            $user->getKey() === 700 &&
            !$user::isSoftDeletable(),
        'Original values, attribute subsets and save keys',
    );
    $conditional = $user
        ->when(true, ($model, $_) ==> $model->setAttribute(#bio, 'set'))
        ->unless(true, ($model, $_) ==> $model->setAttribute(#bio, 'unset'));
    invariant($conditional->bio === 'set', 'Models are conditionable');
}

async function model_strictness(Executor $db): Awaitable<void> {
    Users::shouldBeStrict();
    try {
        invariant(
            Users::preventsLazyLoading() &&
                Users::preventsAccessingMissingAttributes() &&
                Users::preventsSilentlyDiscardingAttributes(),
            'shouldBeStrict enables every check',
        );
        $users = await Users::query($db)->orderBy(#id)->take(2)->get();
        invariant(
            C\count($users) === 2 && $users[0]->preventsLazyLoading,
            'Models hydrated together prevent lazy loading',
        );
        $blocked = false;
        try {
            await $users[0]->getRelationValue(#posts);
        } catch (\Illuminate\Database\LazyLoadingViolationException $e) {
            $blocked =
                $e->relation === 'posts' && $e->model === \get_class($users[0]);
        }
        $single = await Users::query($db)->orderBy(#id)->firstOrFail();
        $loaded = await $single->getRelationValue(#posts);
        $seen = new \HH\Lib\Ref(vec[]);
        Users::handleLazyLoadingViolationUsing(($_model, $name) ==> {
            $seen->value[] = $name;
        });
        $logged = await $users[1]->getRelationValue(#posts);
        invariant(
            $blocked &&
                !$single->preventsLazyLoading &&
                C\count($loaded) >= 0 &&
                C\count($logged) >= 0 &&
                $seen->value === vec['posts'],
            'Lazy loading is blocked or reported',
        );

        $partial = await (new Users($db))->newFromBuilder(dict['id' => 1]);
        $missing = false;
        try {
            $partial->getAttribute(#email);
        } catch (\Illuminate\Database\Eloquent\MissingAttributeException $_) {
            $missing = true;
        }
        $reported = new \HH\Lib\Ref(vec[]);
        Users::handleMissingAttributeViolationUsing(($_model, $key, $_e) ==> {
            $reported->value[] = $key;
        });
        $partial->getAttribute(#bio);
        invariant(
            $missing && $reported->value === vec['bio'],
            'Missing attributes are rejected or reported',
        );
    } finally {
        Users::shouldBeStrict(false);
        Users::handleLazyLoadingViolationUsing(null);
        Users::handleMissingAttributeViolationUsing(null);
    }
}

<<__EntryPoint>>
async function test_model_lookup(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : SQLiteConnector::open(':memory:')
    );
    try {
        await $db->execute(Sql::raw(
            'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TEMPORARY TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE, metadata TEXT)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TEMPORARY TABLE note_links (note_id BIGINT NOT NULL, linked_type VARCHAR(40) NOT NULL, linked_id BIGINT NOT NULL, PRIMARY KEY (note_id, linked_type, linked_id))',
        ));
        foreach (vec[0, 10, 10, 20] as $index => $score) {
            $id = $index + 1;
            await Users::insert(
                shape(
                    'id' => $id,
                    'name' => 'User '.$id,
                    'email' => 'user'.$id.'@example.org',
                    'score' => $score,
                ),
                $db,
            );
        }
        await Posts::insertMany(
            vec[
                shape('id' => 11, 'user_id' => 1, 'title' => 'First'),
                shape('id' => 12, 'user_id' => 1, 'title' => 'Second'),
                shape('id' => 13, 'user_id' => 3, 'title' => 'Other'),
                shape('id' => 14, 'user_id' => 4, 'title' => 'A / B?'),
            ],
            $db,
        );

        model_lookup_exception_metadata();
        await model_lookup_queries($db);
        await model_find_or_fail($db);
        await model_lookup_relations($db);
        await model_lookup_http($db);
        await model_lookup_route_bindings($db);
        await model_static_queries($db);
        await model_identity($db);
        await model_query_creation($db);
        await model_attribute_helpers($db);
        await model_strictness($db);
        echo "Model lookup exceptions passed\n";
    } finally {
        await $db->close();
    }
}
