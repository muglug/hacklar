namespace Hacklar\Test\Laravel\Integration\Routing;

use namespace App\Models;
use namespace HH\Lib\C;
use type Hacklar\{RouteModelBinding, Sql};
use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Http\{JsonResponse, Request};

/**
 * Port of laravel/framework
 * tests/Integration/Routing/ImplicitModelRouteBindingTest.php.
 *
 * The models are generated fixtures (tests/fixtures/relations/imb_*.json)
 * over an in-memory SQLite database: ImbUser soft deletes and has many
 * posts and comments, ImbPost has many tags, and ImbTag (ULID key) and
 * ImbComment (UUID key) route by slug. Laravel reads the bound models from
 * the route closure's parameter types; a Hack route names them with
 * bindModels(). Each model's binding resolves through the model's
 * resolveRouteBinding() (resolveSoftDeletableRouteBinding() on withTrashed()
 * routes), and a child binding through its parent's has-many relation and
 * resolveRouteBindingQuery(), as Laravel's resolveChildRouteBinding()
 * does. Route closures return the models' arrays as JSON. The 'web'
 * middleware group and app.key are left off the routes; they play no part
 * in the binding.
 *
 * Left out: testWithRouteCachingEnabled and
 * testEnforceScopingImplicitRouteBindingsWithRouteCachingEnabled (route
 * caching is not ported).
 */
final class ImplicitModelRouteBindingTest extends ApplicationTestCase {
    private ?Connection $db = null;

    <<__Override>>
    protected function setUp(): void {
        parent::setUp();
        $this->db = null;
    }

    private async function db(): Awaitable<Connection> {
        if ($this->db is nonnull) return $this->db;
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE imb_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL, deleted_at DATETIME NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE imb_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE imb_tags (id VARCHAR(26) NOT NULL PRIMARY KEY, slug VARCHAR(255) NOT NULL, post_id INTEGER NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE imb_comments (id VARCHAR(36) NOT NULL PRIMARY KEY, slug VARCHAR(255) NOT NULL, user_id INTEGER NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        $this->db = $db;
        return $db;
    }

    private function userBinding(Connection $db): RouteModelBinding {
        $model = new Models\ImbUser($db, shape('name' => ''));
        return RouteModelBinding::forModel<Models\ImbUser>(
            ($value, $field) ==> $model->resolveRouteBinding($value, $field),
        )
            ->withSoftDeletable<Models\ImbUser>(
                ($value, $field) ==>
                    $model->resolveSoftDeletableRouteBinding($value, $field),
            );
    }

    private function postBinding(Connection $db): RouteModelBinding {
        $model = new Models\ImbPost($db, shape('user_id' => 0));
        return RouteModelBinding::forChild<Models\ImbUser, Models\ImbPost>(
            ($value, $field) ==> $model->resolveRouteBinding($value, $field),
            async ($user, $value, $field) ==> {
                $posts = $user->posts();
                return await $posts->getRelated()
                    ->resolveRouteBindingQuery(
                        $posts->getQuery(),
                        $value,
                        $field,
                    )
                    ->first();
            },
        );
    }

    private function commentBinding(Connection $db): RouteModelBinding {
        $model =
            new Models\ImbComment($db, shape('slug' => '', 'user_id' => 0));
        return RouteModelBinding::forChild<Models\ImbUser, Models\ImbComment>(
            ($value, $field) ==> $model->resolveRouteBinding($value, $field),
            async ($user, $value, $field) ==> {
                $comments = $user->comments();
                return await $comments->getRelated()
                    ->resolveRouteBindingQuery(
                        $comments->getQuery(),
                        $value,
                        $field,
                    )
                    ->first();
            },
        );
    }

    private function tagBinding(Connection $db): RouteModelBinding {
        $model = new Models\ImbTag($db, shape('slug' => '', 'post_id' => 0));
        return RouteModelBinding::forChild<Models\ImbPost, Models\ImbTag>(
            ($value, $field) ==> $model->resolveRouteBinding($value, $field),
            async ($post, $value, $field) ==> {
                $tags = $post->tags();
                return await $tags->getRelated()
                    ->resolveRouteBindingQuery(
                        $tags->getQuery(),
                        $value,
                        $field,
                    )
                    ->first();
            },
        );
    }

    // The bound route parameters' arrays, as the closures' return values.
    private static function respond(string ...$parameters): (function(
        Request,
    ): Awaitable<JsonResponse>) {
        return async (Request $request) ==> {
            $models = vec[];
            foreach ($parameters as $name) {
                $model = $request->route()?->parameter($name);
                invariant(
                    $model
                        is \Illuminate\Database\Eloquent\Model<_, _, _, _, _>,
                    'Expected a bound model',
                );
                $models[] = $model->toArray();
            }
            return
                new JsonResponse(C\count($models) === 1 ? $models[0] : $models);
        };
    }

    public async function testWithoutRouteCachingEnabled(): Awaitable<void> {
        $db = await $this->db();
        $user = await Models\ImbUser::create(shape('name' => 'Dries'), $db);

        $this->app
            ->router()
            ->post('/user/{user}', self::respond('user'))
            ->bindModels(dict['user' => $this->userBinding($db)]);

        $response = await $this->postJson('/user/'.$user->id);

        $response->assertJson(dict['id' => $user->id, 'name' => $user->name]);
        self::assertTrue(
            $user->is($response->baseRequest?->route()?->parameter('user')),
        );
    }

    public async function testSoftDeletedModelsAreNotRetrieved(
    ): Awaitable<void> {
        $db = await $this->db();
        $user = await Models\ImbUser::create(shape('name' => 'Dries'), $db);
        await $user->delete();

        $this->app
            ->router()
            ->post('/user/{user}', self::respond('user'))
            ->bindModels(dict['user' => $this->userBinding($db)]);

        $response = await $this->postJson('/user/'.$user->id);

        $response->assertStatus(404);
    }

    public async function testSoftDeletedModelsCanBeRetrievedUsingWithTrashedMethod(
    ): Awaitable<void> {
        $db = await $this->db();
        $user = await Models\ImbUser::create(shape('name' => 'Dries'), $db);
        await $user->delete();

        $this->app
            ->router()
            ->post('/user/{user}', self::respond('user'))
            ->bindModels(dict['user' => $this->userBinding($db)])
            ->withTrashed();

        $response = await $this->postJson('/user/'.$user->id);

        $response->assertJson(dict['id' => $user->id, 'name' => $user->name]);
        self::assertTrue(
            $user->is($response->baseRequest?->route()?->parameter('user')),
        );
    }

    public async function testEnforceScopingImplicitRouteBindings(
    ): Awaitable<void> {
        $db = await $this->db();
        $user = await Models\ImbUser::create(shape('name' => 'Dries'), $db);
        $post = await Models\ImbPost::create(shape('user_id' => 2), $db);
        self::assertEmpty(await $user->posts()->get());

        $router = $this->app->router();
        $router->scopeBindings()->group($router ==> {
            $router
                ->get('/user/{user}/post/{post}', self::respond('user', 'post'))
                ->bindModels(dict[
                    'user' => $this->userBinding($db),
                    'post' => $this->postBinding($db),
                ]);
        });

        $response = await $this->getJson('/user/'.$user->id.'/post/'.$post->id);

        $response->assertNotFound();
    }

    public async function testEnforceScopingImplicitRouteBindingsWithTrashedAndChildWithNoSoftDeleteTrait(
    ): Awaitable<void> {
        $db = await $this->db();
        $user = await Models\ImbUser::create(shape('name' => 'Dries'), $db);
        $post =
            await Models\ImbPost::create(shape('user_id' => $user->id), $db);
        await $user->delete();

        $router = $this->app->router();
        $router->scopeBindings()->group($router ==> {
            $router
                ->get('/user/{user}/post/{post}', self::respond('user', 'post'))
                ->bindModels(dict[
                    'user' => $this->userBinding($db),
                    'post' => $this->postBinding($db),
                ])
                ->withTrashed();
        });

        $response = await $this->getJson('/user/'.$user->id.'/post/'.$post->id);

        $response->assertOk();
        $response->assertJson(vec[
            dict['id' => $user->id, 'name' => $user->name],
            dict['id' => 1, 'user_id' => 1],
        ]);
    }

    public async function testWithoutEnforceScopingImplicitRouteBindings(
    ): Awaitable<void> {
        $db = await $this->db();
        $user = await Models\ImbUser::create(shape('name' => 'Dries'), $db);
        $post = await Models\ImbPost::create(shape('user_id' => 2), $db);
        self::assertEmpty(await $user->posts()->get());

        $this->app->router()->group(
            shape('scope_bindings' => false),
            $router ==> {
                $router->get(
                    '/user/{user}/post/{post}',
                    self::respond('user', 'post'),
                )
                    ->bindModels(dict[
                        'user' => $this->userBinding($db),
                        'post' => $this->postBinding($db),
                    ]);
            },
        );

        $response = await $this->getJson('/user/'.$user->id.'/post/'.$post->id);

        $response->assertOk();
        $response->assertJson(vec[
            dict['id' => $user->id, 'name' => $user->name],
            dict['id' => 1, 'user_id' => 2],
        ]);
    }

    public async function testImplicitRouteBindingChildHasUuids(
    ): Awaitable<void> {
        $db = await $this->db();
        $user = await Models\ImbUser::create(shape('name' => 'Dries'), $db);
        $comment = await Models\ImbComment::create(
            shape('slug' => 'slug', 'user_id' => $user->id),
            $db,
        );

        $router = $this->app->router();
        foreach (
            vec[
                '/user/{user}/comment/{comment}',
                '/user/{user}/comment-id/{comment:id}',
                '/user/{user}/comment-slug/{comment:slug}',
            ] as $uri
        )
            $router->get($uri, self::respond('user', 'comment'))
                ->bindModels(dict[
                    'user' => $this->userBinding($db),
                    'comment' => $this->commentBinding($db),
                ]);

        (await $this->getJson('/user/'.$user->id.'/comment/'.$comment->slug))
            ->assertJsonFragment(dict['id' => $comment->id]);
        (
            await $this->getJson('/user/'.$user->id.'/comment-id/'.$comment->id)
        )->assertJsonFragment(dict['id' => $comment->id]);
        (
            await $this->getJson(
                '/user/'.$user->id.'/comment-slug/'.$comment->slug,
            )
        )->assertJsonFragment(dict['id' => $comment->id]);
    }

    public async function testImplicitRouteBindingChildHasUlids(
    ): Awaitable<void> {
        $db = await $this->db();
        $user =
            await Models\ImbUser::create(shape('name' => 'Michael Nabil'), $db);
        $post =
            await Models\ImbPost::create(shape('user_id' => $user->id), $db);
        $tag = await Models\ImbTag::create(
            shape('slug' => 'slug', 'post_id' => $post->id),
            $db,
        );

        $router = $this->app->router();
        foreach (
            vec[
                '/post/{post}/tag/{tag}',
                '/post/{post}/tag-id/{tag:id}',
                '/post/{post}/tag-slug/{tag:slug}',
            ] as $uri
        )
            $router->get($uri, self::respond('post', 'tag'))
                ->bindModels(dict[
                    'post' => $this->postBinding($db),
                    'tag' => $this->tagBinding($db),
                ]);

        (await $this->getJson('/post/'.$post->id.'/tag/'.$tag->slug))
            ->assertJsonFragment(dict['id' => $tag->id]);
        (await $this->getJson('/post/'.$post->id.'/tag-id/'.$tag->id))
            ->assertJsonFragment(dict['id' => $tag->id]);
        (await $this->getJson('/post/'.$post->id.'/tag-slug/'.$tag->slug))
            ->assertJsonFragment(dict['id' => $tag->id]);
    }
}

<<__EntryPoint>>
async function laravel_integration_routing_implicit_model_route_binding_test(
): Awaitable<void> {
    await (new ImplicitModelRouteBindingTest())->run();
}
