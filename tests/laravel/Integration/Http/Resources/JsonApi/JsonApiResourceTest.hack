namespace Hacklar\Test\Laravel\Integration\Http\Resources\JsonApi;

use namespace App\Models;
use namespace HH\Lib\C;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Test\Laravel\Integration\Http\Resources\JsonApi\Fixtures\{
    ArrayBackedJsonApiResource,
    PostResource,
    UserResource,
    UserWithArrayRelationshipResource,
};
use type Illuminate\Http\{JsonResponse, Request};
use type Illuminate\Http\Resources\JsonApi\JsonApiResource;
use function Hacklar\Test\Laravel\Integration\Database\integration_database;

/**
 * Port of laravel/framework
 * tests/Integration/Http/Resources/JsonApi/JsonApiResourceTest.php.
 *
 * The users, posts, comments and profiles become the fixture models
 * DbtJaUser, DbtJaPost, DbtJaComment and DbtJaProfile over an in-memory
 * SQLite database, created directly where Laravel uses factories, and the
 * test routes are the resources' toResponse() with a request carrying the
 * query string. Hack-forced differences:
 * - Resources list relationships keyed by name (to null, a resource class
 *   or a callback), and named attributes are read from the model's array
 *   form.
 * - The custom routes that set loadedRelationshipsMap build the resource
 *   in the test.
 *
 * Left out:
 * - The teams cases (belongs-to-many with two pivots of one team): the
 *   port does not hydrate pivots, so an included team is told apart by
 *   type and id alone (testItCanGenerateJsonApiResponseWithRelationshipsUsingSparseIncluded
 *   keeps its profile and posts).
 * - The chaperone() cases: inverse relations set by chaperone() are not
 *   ported.
 * - The nested-include, depth and redundancy cases, whose fixtures
 *   (chaperonePosts, recursive author/profile chains) depend on the above,
 *   and testAttributesCanBeConditionallyMerged, whose resource reads
 *   attributes through magic properties.
 */
final class JsonApiResourceTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        JsonApiResource::flushState();
        PostResource::$commentsResolutionCount = 0;
    }

    public async function testItCanGenerateJsonApiResponse(): Awaitable<void> {
        $user = await self::user();

        $response = UserResource::make($user)->toResponse(self::request());

        self::assertApiResponse(
            dict['data' => self::userObject($user)],
            $response,
        );
    }

    public async function testItCanGenerateJsonApiResponseWithSparseFieldsets(
    ): Awaitable<void> {
        $user = await self::user();

        $response = UserResource::make($user)
            ->toResponse(
                self::request(dict['fields' => dict['users' => 'name']]),
            );

        self::assertApiResponse(
            dict[
                'data' => dict[
                    'id' => (string)$user->getKey(),
                    'type' => 'users',
                    'attributes' => dict['name' => $user->name],
                ],
            ],
            $response,
        );
    }

    public async function testItCanGenerateJsonApiResponseWithEmptySparseFieldsets(
    ): Awaitable<void> {
        $user = await self::user();

        $response = UserResource::make($user)
            ->toResponse(self::request(dict['fields' => dict['users' => '']]));

        self::assertApiResponse(
            dict[
                'data' =>
                    dict['id' => (string)$user->getKey(), 'type' => 'users'],
            ],
            $response,
        );
    }

    public async function testItCanGenerateJsonApiResponseWithEmptyRelationshipsUsingSparseIncluded(
    ): Awaitable<void> {
        $user = await self::user();

        $response = UserResource::make($user)
            ->toResponse(self::request(dict['include' => 'posts']));

        $object = self::userObject($user);
        $object['relationships'] = dict['posts' => dict['data' => vec[]]];
        self::assertApiResponse(dict['data' => $object], $response);
    }

    public async function testItCanGenerateJsonApiResponseWithRelationshipsUsingSparseIncluded(
    ): Awaitable<void> {
        $user = await self::user();
        $db = self::db();
        $profile = await Models\DbtJaProfile::query($db)->create(shape(
            'user_id' => (int)$user->getKey(),
            'date_of_birth' => '2011-06-09',
            'timezone' => 'America/Chicago',
        ));
        $first = await self::post($user, 'First');
        $second = await self::post($user, 'Second');

        $response = UserResource::make($user)
            ->toResponse(self::request(dict['include' => 'profile,posts']));

        $object = self::userObject($user);
        $object['relationships'] = dict[
            'profile' => dict[
                'data' => dict[
                    'id' => (string)$profile->getKey(),
                    'type' => 'profiles',
                ],
            ],
            'posts' => dict[
                'data' => vec[
                    dict['id' => (string)$first->getKey(), 'type' => 'posts'],
                    dict['id' => (string)$second->getKey(), 'type' => 'posts'],
                ],
            ],
        ];
        self::assertApiResponse(
            dict[
                'data' => $object,
                'included' => vec[
                    dict[
                        'id' => (string)$profile->getKey(),
                        'type' => 'profiles',
                        'attributes' => dict[
                            'timezone' => 'America/Chicago',
                            // The generated model casts the DATE column.
                            'date_of_birth' => '2011-06-09T00:00:00.000000Z',
                        ],
                    ],
                    self::postObject($first),
                    self::postObject($second),
                ],
            ],
            $response,
        );
    }

    public async function testItCanResolveRelationshipWithCustomNameAndResourceClass(
    ): Awaitable<void> {
        $user = await self::user();
        $post = await self::post($user, 'Hello');

        $response = PostResource::make($post)
            ->toResponse(self::request(dict['include' => 'author']));

        $object = self::postObject($post);
        $object['relationships'] = dict[
            'author' => dict[
                'data' => dict[
                    'id' => (string)$user->getKey(),
                    'type' => 'authors',
                ],
            ],
        ];
        $author = self::userObject($user);
        $author['type'] = 'authors';
        self::assertApiResponse(
            dict['data' => $object, 'included' => vec[$author]],
            $response,
        );
    }

    public async function testItResolvesRelationshipThroughClosureReturningResourceCollection(
    ): Awaitable<void> {
        $user = await self::user();
        $post = await self::post($user, 'Hello');
        $db = self::db();
        $public = await Models\DbtJaComment::query($db)->create(shape(
            'post_id' => (int)$post->getKey(),
            'content' => 'public',
        ));
        await Models\DbtJaComment::query($db)->create(shape(
            'post_id' => (int)$post->getKey(),
            'content' => 'private',
        ));
        await $post->loadMissing(#comments);

        $data = PostResource::make($post)
            ->toResponse(self::request(dict['include' => 'comments']))
            ->getData() as KeyedContainer<_, _>;

        self::assertSame(1, PostResource::$commentsResolutionCount);
        self::assertEquals(
            dict[
                'comments' => dict[
                    'data' => vec[dict[
                        'id' => (string)$public->getKey(),
                        'type' => 'comments',
                    ]],
                ],
            ],
            ($data['data'] as KeyedContainer<_, _>)['relationships'],
        );
        self::assertEquals(
            vec[dict[
                'id' => (string)$public->getKey(),
                'type' => 'comments',
                'attributes' => dict['content' => 'public'],
            ]],
            $data['included'],
        );
    }

    public async function testIncludedResourcesCanBeArrayBackedCustomResources(
    ): Awaitable<void> {
        $user = await self::user();
        $resource = new UserWithArrayRelationshipResource($user);
        $resource->loadedRelationshipsMap = vec[tuple(
            new ArrayBackedJsonApiResource(dict['id' => 99, 'name' => 'test']),
            'things',
            '99',
            true,
        )];

        $data = $resource->toResponse(self::request())->getData()
            as KeyedContainer<_, _>;

        $object = $data['data'] as KeyedContainer<_, _>;
        self::assertSame((string)$user->getKey(), $object['id']);
        self::assertSame('users', $object['type']);
        self::assertEquals(
            vec[dict[
                'id' => '99',
                'type' => 'things',
                'attributes' => dict['name' => 'test'],
            ]],
            $data['included'],
        );
    }

    public function testTopLevelArrayBackedCustomResourceCanGenerateJsonApiResponse(
    ): void {
        $response = (
            new ArrayBackedJsonApiResource(dict['id' => 99, 'name' => 'test'])
        )->toResponse(self::request());

        self::assertApiResponse(
            dict[
                'data' => dict[
                    'id' => '99',
                    'type' => 'things',
                    'attributes' => dict['name' => 'test'],
                ],
            ],
            $response,
        );
    }

    public async function testDifferentModelInstancesWithSameTypeAndIdAreDeduplicated(
    ): Awaitable<void> {
        $user = await self::user();
        $db = self::db();
        $instance1 = await Models\DbtJaUser::query($db)->findOrFail(
            (int)$user->getKey(),
        );
        $instance2 = await Models\DbtJaUser::query($db)->findOrFail(
            (int)$user->getKey(),
        );
        $resource = new UserWithArrayRelationshipResource($user);
        $resource->loadedRelationshipsMap = vec[
            tuple(
                new UserResource($instance1),
                'users',
                (string)$instance1->getKey(),
                true,
            ),
            tuple(
                new UserResource($instance2),
                'users',
                (string)$instance2->getKey(),
                true,
            ),
        ];

        $data = $resource->toResponse(self::request())->getData()
            as KeyedContainer<_, _>;

        $included = $data['included'] as vec<_>;
        self::assertCount(1, $included);
        $first = $included[0] as KeyedContainer<_, _>;
        self::assertSame('users', $first['type']);
        self::assertSame((string)$user->getKey(), $first['id']);
    }

    public function testJsonApiInformationIsAddedWhenConfigured(): void {
        JsonApiResource::configure(
            '1.1',
            vec[],
            vec[],
            dict['copyright' => 'x'],
        );

        $data = (new ArrayBackedJsonApiResource(dict['id' => 1, 'name' => 'a']))
            ->toResponse(self::request())
            ->getData() as KeyedContainer<_, _>;

        self::assertEquals(
            dict['version' => '1.1', 'meta' => dict['copyright' => 'x']],
            $data['jsonapi'],
        );
    }

    private static ?\Illuminate\Database\Connection $db = null;

    // The test's database, made by user().
    public static function db(): \Illuminate\Database\Connection {
        $db = self::$db;
        invariant($db is nonnull, 'user() makes the database');
        return $db;
    }

    public static async function user(): Awaitable<Models\DbtJaUser> {
        $db = await integration_database();
        self::$db = $db;
        foreach (json_api_tables() as $ddl)
            await $db->execute($ddl);
        return await Models\DbtJaUser::query($db)->create(shape(
            'name' => 'Taylor Otwell',
            'email' => 'taylor@laravel.com',
        ));
    }

    public static async function post(
        Models\DbtJaUser $user,
        string $title,
    ): Awaitable<Models\DbtJaPost> {
        $db = self::db();
        return await Models\DbtJaPost::query($db)->create(shape(
            'user_id' => (int)$user->getKey(),
            'title' => $title,
            'content' => $title.' content',
        ));
    }

    public static function request(
        dict<string, mixed> $query = dict[],
    ): Request {
        return Request::create(
            C\is_empty($query) ? '/' : '/?'.\http_build_query($query),
        );
    }

    public static function userObject(
        Models\DbtJaUser $user,
    ): dict<string, mixed> {
        return dict[
            'id' => (string)$user->getKey(),
            'type' => 'users',
            'attributes' =>
                dict['name' => $user->name, 'email' => $user->email],
        ];
    }

    public static function postObject(
        Models\DbtJaPost $post,
    ): dict<string, mixed> {
        return dict[
            'id' => (string)$post->getKey(),
            'type' => 'posts',
            'attributes' => dict[
                'title' => $post->title,
                'content' => $post->content,
            ],
        ];
    }

    // assertExactJson and the JSON:API content type.
    public static function assertApiResponse(
        mixed $expected,
        JsonResponse $response,
    ): void {
        self::assertSame(
            vec['application/vnd.api+json'],
            $response->headerValues('Content-Type'),
        );
        self::assertEquals($expected, $response->getData());
    }
}

function json_api_tables(): vec<Sql> {
    return vec[
        Sql::raw(
            'CREATE TABLE IF NOT EXISTS dbt_ja_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, email VARCHAR(255) NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE IF NOT EXISTS dbt_ja_posts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, title VARCHAR(255) NOT NULL, content TEXT NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE IF NOT EXISTS dbt_ja_comments (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, post_id INTEGER NOT NULL, user_id INTEGER NULL, content TEXT NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE IF NOT EXISTS dbt_ja_profiles (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, date_of_birth DATE NULL, timezone VARCHAR(255) NULL)',
        ),
        Sql::raw(
            'CREATE TABLE IF NOT EXISTS dbt_ja_teams (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, name VARCHAR(255) NOT NULL, personal_team BOOLEAN NOT NULL)',
        ),
        Sql::raw(
            'CREATE TABLE IF NOT EXISTS dbt_ja_team_user (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, team_id INTEGER NOT NULL, user_id INTEGER NOT NULL, role VARCHAR(255) NULL)',
        ),
    ];
}

<<__EntryPoint>>
async function laravel_integration_http_resources_json_api_resource_test(
): Awaitable<void> {
    await (new JsonApiResourceTest())->run();
}
