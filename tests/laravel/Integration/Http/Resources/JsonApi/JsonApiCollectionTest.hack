namespace Hacklar\Test\Laravel\Integration\Http\Resources\JsonApi;

use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Test\Laravel\Integration\Http\Resources\JsonApi\Fixtures\{
    ArrayBackedJsonApiResource,
    UserResource,
};
use type Illuminate\Http\Resources\JsonApi\JsonApiResource;

/**
 * Port of laravel/framework
 * tests/Integration/Http/Resources/JsonApi/JsonApiCollectionTest.php.
 *
 * The /users route's User::paginate(5)->toResourceCollection() is
 * UserResource::collection() over the created users, so the pagination
 * links and meta are not part of the response. Left out, as in
 * JsonApiResourceTest: the belongs-to-many team cases (pivots are not
 * hydrated) and the cases needing the chaperone and nested fixtures.
 * testItCanGenerateJsonApiResponseForObjectBackedResources uses the
 * array-backed fixture, since Hack objects have no dynamic properties.
 */
final class JsonApiCollectionTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        JsonApiResource::flushState();
    }

    public async function testItCanGenerateJsonApiResponse(): Awaitable<void> {
        $users = vec[await JsonApiResourceTest::user()];
        $users[] = await self::user('Second', 'second@laravel.com');

        $response = UserResource::collection($users)
            ->toResponse(JsonApiResourceTest::request());

        JsonApiResourceTest::assertApiResponse(
            dict[
                'data' => Vec\map(
                    $users,
                    $user ==> JsonApiResourceTest::userObject($user),
                ),
            ],
            $response,
        );
    }

    public async function testItCanGenerateJsonApiResponseWithSparseFieldsets(
    ): Awaitable<void> {
        $user = await JsonApiResourceTest::user();

        $response = UserResource::collection(vec[$user])
            ->toResponse(JsonApiResourceTest::request(dict[
                'fields' => dict['users' => 'name'],
            ]));

        JsonApiResourceTest::assertApiResponse(
            dict[
                'data' => vec[dict[
                    'id' => (string)$user->getKey(),
                    'type' => 'users',
                    'attributes' => dict['name' => $user->name],
                ]],
            ],
            $response,
        );
    }

    public async function testItCanGenerateJsonApiResponseWithRelationshipsUsingSparseIncluded(
    ): Awaitable<void> {
        $first = await JsonApiResourceTest::user();
        $second = await self::user('Second', 'second@laravel.com');
        $post = await JsonApiResourceTest::post($second, 'Hello');

        $response = UserResource::collection(vec[$first, $second])
            ->toResponse(
                JsonApiResourceTest::request(dict['include' => 'posts']),
            );

        $firstObject = JsonApiResourceTest::userObject($first);
        $firstObject['relationships'] = dict['posts' => dict['data' => vec[]]];
        $secondObject = JsonApiResourceTest::userObject($second);
        $secondObject['relationships'] = dict[
            'posts' => dict[
                'data' => vec[
                    dict['id' => (string)$post->getKey(), 'type' => 'posts'],
                ],
            ],
        ];
        JsonApiResourceTest::assertApiResponse(
            dict[
                'data' => vec[$firstObject, $secondObject],
                'included' => vec[JsonApiResourceTest::postObject($post)],
            ],
            $response,
        );
        self::assertTrue($first->relationLoaded(#posts));
        self::assertTrue($second->relationLoaded(#posts));
    }

    public function testItCanGenerateJsonApiResponseForObjectBackedResources(
    ): void {
        $response = ArrayBackedJsonApiResource::collection(vec[
            dict['id' => 1, 'name' => 'First'],
            dict['id' => 2, 'name' => 'Second'],
        ])->toResponse(JsonApiResourceTest::request());

        JsonApiResourceTest::assertApiResponse(
            dict[
                'data' => vec[
                    dict[
                        'id' => '1',
                        'type' => 'things',
                        'attributes' => dict['name' => 'First'],
                    ],
                    dict[
                        'id' => '2',
                        'type' => 'things',
                        'attributes' => dict['name' => 'Second'],
                    ],
                ],
            ],
            $response,
        );
    }

    private static async function user(
        string $name,
        string $email,
    ): Awaitable<\App\Models\DbtJaUser> {
        return await \App\Models\DbtJaUser::query(JsonApiResourceTest::db())
            ->create(shape('name' => $name, 'email' => $email));
    }
}

<<__EntryPoint>>
async function laravel_integration_http_resources_json_api_collection_test(
): Awaitable<void> {
    await (new JsonApiCollectionTest())->run();
}
