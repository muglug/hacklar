namespace Hacklar\Test\Laravel\Integration\Http;

use namespace App\Models;
use namespace HH\Lib\{C, Str};
use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Test\Laravel\Integration\Http\Fixtures\{
    ArrayResource,
    AuthorResourceWithOptionalRelationship,
    AuthorResourceWithOptionalRelationshipAggregates,
    AuthorResourceWithOptionalRelationshipCounts,
    AuthorResourceWithOptionalRelationshipExists,
    EmptyPostCollectionResource,
    FilteringResource,
    ObjectResource,
    Person,
    Post,
    PostCollectionResource,
    PostCollectionResourceUsingAttribute,
    PostCollectionResourceWithPaginationInformation,
    PostResource,
    PostResourceWithAnonymousResourceCollectionWithPaginationInformation,
    PostResourceWithExtraData,
    PostResourceWithJsonOptions,
    PostResourceWithOptionalAttributes,
    PostResourceWithOptionalData,
    PostResourceWithOptionalMerging,
    PostResourceWithOptionalRelationship,
    PostResourceWithOptionalRelationshipUsingNamedParameters,
    PostResourceWithUnlessOptionalData,
    PostResourceWithoutWrap,
    ReallyEmptyPostResource,
    RelPostResource,
    ResourceWithPreserveKeysAttribute,
    ResourceWithPreservedKeys,
    SerializablePostResource,
};
use type Illuminate\Database\Connection;
use type Illuminate\Http\{JsonResponse, Request};
use type Illuminate\Http\Resources\{MergeValue, MissingValue};
use type Illuminate\Http\Resources\Json\{
    AnonymousResourceCollection,
    JsonResource,
    ResourceCollection,
};
use type Illuminate\Pagination\{Cursor, CursorPaginator, LengthAwarePaginator};
use type Illuminate\Support\Collection;
use function Hacklar\Test\Laravel\Database\relation_database;

/**
 * Port of laravel/framework tests/Integration/Http/ResourceTest.php.
 *
 * Routes are not registered: each test builds the resource and calls
 * toResponse() with a request, then reads the JsonResponse. assertJson
 * becomes a recursive subset check over the decoded data and
 * assertExactJson an equality check. Resources declare their TResource
 * and read the typed $this->resource; the Post fixture is a plain
 * arrayable value, and the relation, count, exists and aggregate tests
 * use the RelPost and RelUser fixture models over in-memory SQLite. when()
 * and its siblings take evaluated values in place of closures, merges sit
 * at explicit integer keys, and new JsonResource($data) is an
 * ArrayResource, since JsonResource is abstract. Classes that change the
 * wrapper override wrapper() and forcesWrapping() in place of
 * redeclaring the statics. Relation counts, exists and aggregates come
 * from withCount(), withExists() and withMax() queries, as typed models
 * take no arbitrary attributes.
 *
 * Left out:
 * - testResourcesMayHaveOptionalHasAttributes and its default-value test,
 *   testResourcesMayHaveOptionalAppendedAttributes and its default-value
 *   test: generated models fix their columns and declare no appended
 *   accessor for the fixture.
 * - testResourcesMayHaveOptionalPivotRelationships and the strict-mode
 *   pivot test: related models are not hydrated with a pivot.
 * - testResourceIsUrlRoutable, testNamedRoutesAreUrlRoutable: resources
 *   are not UrlRoutable.
 * - testResourcesMayCustomizeJsonOptionsWithTypeHintedConstructor: the
 *   PHP-only constructor type hint is what it checks.
 * - testCollectionResourcesMustCollectResources: $collects is typed, so a
 *   non-resource class does not type-check.
 * - testPostTooLargeException: it tests ValidatePostSize, not resources.
 * - testItThrowsNoErrorInStrictModeWhenResourceIsPaginated: the fixture
 *   Post is not a model.
 * The paginated JSON options test expects this port's paginator labels,
 * Previous and Next, in place of Laravel's translated
 * "&laquo; Previous" and "Next &raquo;".
 * Added: <<Collects>> and <<PreserveKeys>> attributes, and make()
 * checking its value against TResource.
 *
 * Left out by name:
 * - Optional has/appended attributes with defaults (generated models fix
 *   their columns and declare no appended accessor for the fixture):
 *   testResourcesWithOptionalHasAttributesReturnDefaultValuesAndNotMissingValues,
 *   testResourcesWithOptionalAppendedAttributesReturnDefaultValuesAndNotMissingValues.
 * - Optional pivot relationships (related models are not hydrated with a
 *   pivot):
 *   testResourceDoesNotThrowErrorWhenUsingEloquentStrictModeAndCheckingOptionalPivotRelationship,
 *   testResourcesMayHaveOptionalPivotRelationshipsWithCustomAccessor.
 */
final class ResourceTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        JsonResource::flushState();
    }

    public function testResourceMayBeConvetedToArray(): void {
        $resource = new ArrayResource(dict[
            'id' => 1,
            'name' => 'Taylor Otwell',
            'posts' => new AnonymousResourceCollection(
                vec[
                    new Post(shape(
                        'id' => 5,
                        'title' => 'Test Title',
                        'abstract' => 'Test abstract',
                    )),
                    new Post(shape(
                        'id' => 10,
                        'title' => 'Another Test Title',
                        'abstract' => 'Another Test abstract',
                    )),
                ],
                PostResource::class,
            ),
        ]);

        $request = self::request();
        $userAsArray = $resource->toArray($request) as dict<_, _>;

        self::assertSame(1, $userAsArray['id'] ?? null);
        self::assertSame('Taylor Otwell', $userAsArray['name'] ?? null);

        $posts = $userAsArray['posts'] ?? null;
        self::assertInstanceOf(AnonymousResourceCollection::class, $posts);
        $posts as AnonymousResourceCollection;
        self::assertSame(PostResource::class, $posts->collects);

        $postsAsArray = $posts->toArray($request) as KeyedContainer<_, _>;
        self::assertCount(2, $postsAsArray);
        self::assertSame(
            dict['id' => 5, 'title' => 'Test Title', 'custom' => true],
            $postsAsArray[0],
        );
        self::assertSame(
            dict['id' => 10, 'title' => 'Another Test Title', 'custom' => true],
            $postsAsArray[1],
        );
    }

    public function testResourcesMayBeConvertedToJson(): void {
        $response = (
            new PostResource(new Post(shape(
                'id' => 5,
                'title' => 'Test Title',
                'abstract' => 'Test abstract',
            )))
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict['data' => dict['id' => 5, 'title' => 'Test Title']],
            $response,
        );
    }

    public function testResourcesMayBeConvertedToJsonWithToJsonMethod(): void {
        $resource = new PostResource(new Post(shape(
            'id' => 5,
            'title' => 'Test Title',
            'abstract' => 'Test abstract',
        )));

        self::assertSame(
            '{"id":5,"title":"Test Title","custom":true}',
            $resource->toJson(),
        );
    }

    public function testAnObjectsMayBeConvertedToJson(): void {
        $response = ObjectResource::make(new Person('Bob', 40))
            ->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(
            dict['data' => dict['name' => 'Bob', 'age' => 40]],
            $response,
        );
    }

    public function testArraysWithObjectsMayBeConvertedToJson(): void {
        $objects = vec[new Person('Bob', 40), new Person('Jack', 25)];

        $response = ObjectResource::collection($objects)
            ->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(
            dict[
                'data' => vec[
                    dict['name' => 'Bob', 'age' => 40],
                    dict['name' => 'Jack', 'age' => 25],
                ],
            ],
            $response,
        );
    }

    public function testResourcesMayHaveNoWrap(): void {
        $response = (
            new PostResourceWithoutWrap(new Post(shape(
                'id' => 5,
                'title' => 'Test Title',
            )))
        )->toResponse(self::request());

        self::assertJson(dict['id' => 5, 'title' => 'Test Title'], $response);
    }

    public function testResourcesMayHaveOptionalValues(): void {
        $response = (
            new PostResourceWithOptionalData(new Post(shape(
                'id' => 5,
            )))
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict[
                'data' => dict[
                    'id' => 5,
                    'second' => 'value',
                    'third' => 'value',
                    'fourth' => 'default',
                    'fifth' => 'default',
                ],
            ],
            $response,
        );
    }

    public function testResourcesMayHaveOptionalValuesUsingUnless(): void {
        $response = (
            new PostResourceWithUnlessOptionalData(new Post(shape(
                'id' => 5,
            )))
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict[
                'data' => dict[
                    'id' => 5,
                    'first' => 'value',
                    'fourth' => 'value',
                    'fifth' => 'value',
                ],
            ],
            $response,
        );
    }

    public function testResourcesMayHaveOptionalSelectedAttributes(): void {
        $response = (
            new PostResourceWithOptionalAttributes(new Post(shape(
                'id' => 5,
            )))
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict['data' => dict['id' => 5, 'title' => 'no title']],
            $response,
        );
    }

    public function testResourcesMayHaveOptionalMerges(): void {
        $response = (
            new PostResourceWithOptionalMerging(new Post(shape(
                'id' => 5,
            )))
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(
            dict['data' => dict['id' => 5, 'second' => 'value']],
            $response,
        );
    }

    public async function testResourcesMayHaveOptionalRelationships(
    ): Awaitable<void> {
        $db = await relation_database();
        $post = self::relPost($db);

        $response = (new PostResourceWithOptionalRelationship($post))
            ->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(dict['data' => dict['id' => 5]], $response);
    }

    public async function testResourcesMayHaveOptionalRelationshipCounts(
    ): Awaitable<void> {
        $db = await relation_database();
        $user = self::relUser($db);

        $response = (new AuthorResourceWithOptionalRelationshipCounts($user))
            ->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(
            dict['data' => dict['id' => 1, 'contracts' => 'None']],
            $response,
        );
    }

    public async function testResourcesMayLoadOptionalRelationshipCounts(
    ): Awaitable<void> {
        $db = await self::seed();
        $user = await Models\RelUser::query($db)
            ->withCount(#posts)
            ->firstOrFail();

        $response = (new AuthorResourceWithOptionalRelationshipCounts($user))
            ->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(
            dict[
                'data' => dict[
                    'id' => 1,
                    'posts' => 2,
                    'contracts' => '2 posts',
                ],
            ],
            $response,
        );
    }

    public async function testResourcesMayHaveOptionalRelationshipExists(
    ): Awaitable<void> {
        $db = await relation_database();
        $user = self::relUser($db);

        $response = (new AuthorResourceWithOptionalRelationshipExists($user))
            ->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(
            dict['data' => dict['id' => 1, 'has_posts_text' => 'No']],
            $response,
        );
    }

    public async function testResourcesMayLoadOptionalRelationshipExists(
    ): Awaitable<void> {
        $db = await self::seed();
        $user = await Models\RelUser::query($db)
            ->withExists(#posts)
            ->firstOrFail();

        $response = (new AuthorResourceWithOptionalRelationshipExists($user))
            ->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(
            dict[
                'data' => dict[
                    'id' => 1,
                    'has_posts' => true,
                    'has_posts_text' => 'Yes',
                ],
            ],
            $response,
        );
    }

    public async function testResourcesMayLoadOptionalRelationships(
    ): Awaitable<void> {
        $db = await relation_database();
        $post = self::relPost($db);
        $post->setRelation(#user, self::relUser($db));

        $response = (new PostResourceWithOptionalRelationship($post))
            ->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(
            dict[
                'data' => dict[
                    'id' => 5,
                    'author' => dict['email' => 'jrrmartin@example.com'],
                    'author_name' => 'jrrmartin@example.com',
                ],
            ],
            $response,
        );
    }

    public async function testResourcesMayLoadOptionalRelationshipAggregates(
    ): Awaitable<void> {
        $db = await self::seed();
        $user = await Models\RelUser::query($db)
            ->withMax(#posts, Models\RelPostFields::id)
            ->firstOrFail();

        $response = (
            new AuthorResourceWithOptionalRelationshipAggregates($user)
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(
            dict[
                'data' => dict[
                    'id' => 1,
                    'latest_post' => 6,
                    'latest_post_text' => 'post 6',
                ],
            ],
            $response,
        );
    }

    public async function testResourcesMayHaveOptionalRelationshipAggregates(
    ): Awaitable<void> {
        $db = await relation_database();
        $user = self::relUser($db);

        $response = (
            new AuthorResourceWithOptionalRelationshipAggregates($user)
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(
            dict[
                'data' => dict[
                    'id' => 1,
                    'latest_post_text' => 'Default Value',
                ],
            ],
            $response,
        );
    }

    public async function testResourcesMayShowsNullForLoadedRelationshipWithValueNull(
    ): Awaitable<void> {
        $db = await relation_database();
        $post = self::relPost($db);
        $post->setRelation(#user, null);

        $response = (new PostResourceWithOptionalRelationship($post))
            ->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(
            dict[
                'data' => dict[
                    'id' => 5,
                    'author' => null,
                    'author_name' => null,
                ],
            ],
            $response,
        );
    }

    public async function testResourcesMayHaveOptionalRelationshipsWithDefaultValues(
    ): Awaitable<void> {
        $db = await relation_database();

        $response = (
            new AuthorResourceWithOptionalRelationship(self::relUser($db))
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(
            dict[
                'data' => dict[
                    'email' => 'jrrmartin@example.com',
                    'posts_count' => 'not loaded',
                    'latest_post_title' => 'not loaded',
                ],
            ],
            $response,
        );
    }

    public async function testResourcesMayHaveLoadedRelationshipsWithValues(
    ): Awaitable<void> {
        $db = await relation_database();
        $user = self::relUser($db);
        $user->setRelation(#posts, vec[self::relPost($db)]);

        $response = (new AuthorResourceWithOptionalRelationship($user))
            ->toResponse(self::request());

        self::assertExactJson(
            dict[
                'data' => dict[
                    'email' => 'jrrmartin@example.com',
                    'posts_count' => '1 posts',
                    'latest_post_title' => 'Test Title',
                ],
            ],
            $response,
        );
    }

    public async function testWhenLoadedUsingNamedDefaultParameterOnMissingRelation(
    ): Awaitable<void> {
        $db = await relation_database();

        $response = (
            new PostResourceWithOptionalRelationshipUsingNamedParameters(
                self::relPost($db),
            )
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(
            dict[
                'data' => dict[
                    'id' => 5,
                    'author_defaulting_to_null' => null,
                    'author_name' => 'Anonymous',
                ],
            ],
            $response,
        );
    }

    public async function testWhenLoadedUsingNamedDefaultParameterOnLoadedRelation(
    ): Awaitable<void> {
        $db = await relation_database();
        $post = self::relPost($db);
        $post->setRelation(#user, self::relUser($db));

        $response = (
            new PostResourceWithOptionalRelationshipUsingNamedParameters($post)
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson(
            dict[
                'data' => dict[
                    'id' => 5,
                    'author' => dict['email' => 'jrrmartin@example.com'],
                    'author_defaulting_to_null' => dict[
                        'email' => 'jrrmartin@example.com',
                    ],
                    'author_name' => 'jrrmartin@example.com',
                ],
            ],
            $response,
        );
    }

    public function testResourcesMayBeSerializable(): void {
        $response = (
            new SerializablePostResource(new Post(shape(
                'id' => 5,
                'title' => 'Test Title',
            )))
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(dict['data' => dict['id' => 5]], $response);
    }

    public function testResourcesMayCustomizeResponses(): void {
        $response = (
            new PostResource(new Post(shape(
                'id' => 5,
                'title' => 'Test Title',
            )))
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertSame('True', $response->headers['X-Resource'] ?? null);
    }

    public function testResourcesMayCustomizeExtraData(): void {
        $response = (
            new PostResourceWithExtraData(new Post(shape(
                'id' => 5,
                'title' => 'Test Title',
            )))
        )->toResponse(self::request());

        self::assertJson(
            dict[
                'data' => dict['id' => 5, 'title' => 'Test Title'],
                'foo' => 'bar',
            ],
            $response,
        );
    }

    public function testResourcesMayCustomizeExtraDataWhenBuildingResponse(
    ): void {
        $response = (
            new PostResourceWithExtraData(new Post(shape(
                'id' => 5,
                'title' => 'Test Title',
            )))
        )->additional(dict['baz' => 'qux'])
            ->toResponse(self::request());

        self::assertJson(
            dict[
                'data' => dict['id' => 5, 'title' => 'Test Title'],
                'foo' => 'bar',
                'baz' => 'qux',
            ],
            $response,
        );
    }

    public function testResourcesMayCustomizeJsonOptions(): void {
        $response = (
            new PostResourceWithJsonOptions(new Post(shape(
                'id' => 5,
                'title' => 'Test Title',
                'reading_time' => 3.0,
            )))
        )->toResponse(self::request());

        self::assertSame(
            '{"data":{"id":5,"title":"Test Title","reading_time":3.0}}',
            $response->getContent(),
        );
    }

    public function testCollectionResourcesMayCustomizeJsonOptions(): void {
        $response = PostResourceWithJsonOptions::collection(new Collection(vec[
            new Post(
                shape(
                    'id' => 5,
                    'title' => 'Test Title',
                    'reading_time' => 3.0,
                ),
            ),
        ]))->toResponse(self::request());

        self::assertSame(
            '{"data":[{"id":5,"title":"Test Title","reading_time":3.0}]}',
            $response->getContent(),
        );
    }

    public function testResourcesMayCustomizeJsonOptionsOnPaginatedResponse(
    ): void {
        $paginator = new LengthAwarePaginator(
            vec[
                new Post(
                    shape(
                        'id' => 5,
                        'title' => 'Test Title',
                        'reading_time' => 3.0,
                    ),
                ),
            ],
            10,
            15,
            1,
        );

        $response = PostResourceWithJsonOptions::collection($paginator)
            ->toResponse(self::request());

        self::assertSame(
            '{"data":[{"id":5,"title":"Test Title","reading_time":3.0}],"links":{"first":"\/?page=1","last":"\/?page=1","prev":null,"next":null},"meta":{"current_page":1,"from":1,"last_page":1,"links":[{"url":null,"label":"Previous","page":null,"active":false},{"url":"\/?page=1","label":"1","page":1,"active":true},{"url":null,"label":"Next","page":null,"active":false}],"path":"\/","per_page":15,"to":1,"total":10}}',
            $response->getContent(),
        );
    }

    public function testCustomHeadersMayBeSetOnResponses(): void {
        $response = (
            new PostResource(new Post(shape(
                'id' => 5,
                'title' => 'Test Title',
            )))
        )->response(self::request())
            ->setStatusCode(202)
            ->header('X-Custom', 'True');

        self::assertSame(202, $response->getStatusCode());
        self::assertSame('True', $response->headers['X-Custom'] ?? null);
    }

    public async function testResourcesMayReceiveProperStatusCodeForFreshModels(
    ): Awaitable<void> {
        $db = await relation_database();
        $post = self::relPost($db);
        $post->wasRecentlyCreated = true;

        $response = (new RelPostResource($post))->toResponse(self::request());

        self::assertSame(201, $response->getStatusCode());
    }

    public function testCollectionsAreNotDoubledWrapped(): void {
        $response = (
            new PostCollectionResource(new Collection(vec[
                new Post(shape('id' => 5, 'title' => 'Test Title')),
            ]))
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict['data' => vec[dict['id' => 5, 'title' => 'Test Title']]],
            $response,
        );
    }

    public function testPaginatorsReceiveLinks(): void {
        $paginator = new LengthAwarePaginator(
            vec[new Post(shape('id' => 5, 'title' => 'Test Title'))],
            10,
            15,
            1,
        );

        $response = (new PostCollectionResource($paginator))
            ->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict[
                'data' => vec[dict['id' => 5, 'title' => 'Test Title']],
                'links' => dict[
                    'first' => '/?page=1',
                    'last' => '/?page=1',
                    'prev' => null,
                    'next' => null,
                ],
                'meta' => dict[
                    'current_page' => 1,
                    'from' => 1,
                    'last_page' => 1,
                    'path' => '/',
                    'per_page' => 15,
                    'to' => 1,
                    'total' => 10,
                ],
            ],
            $response,
        );
    }

    public function testPaginatorResourceCanPreserveQueryParameters(): void {
        $paginator = new LengthAwarePaginator(
            vec[new Post(shape('id' => 2, 'title' => 'Laravel Nova'))],
            3,
            1,
            2,
        );

        $response = PostCollectionResource::make($paginator)
            ->preserveQuery()
            ->toResponse(self::request(dict[
                'framework' => 'laravel',
                'author' => 'Otwell',
                'page' => '2',
            ]));

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict[
                'data' => vec[dict['id' => 2, 'title' => 'Laravel Nova']],
                'links' => dict[
                    'first' => '/?framework=laravel&author=Otwell&page=1',
                    'last' => '/?framework=laravel&author=Otwell&page=3',
                    'prev' => '/?framework=laravel&author=Otwell&page=1',
                    'next' => '/?framework=laravel&author=Otwell&page=3',
                ],
                'meta' => dict[
                    'current_page' => 2,
                    'from' => 2,
                    'last_page' => 3,
                    'path' => '/',
                    'per_page' => 1,
                    'to' => 2,
                    'total' => 3,
                ],
            ],
            $response,
        );
    }

    public function testPaginatorResourceCanReceiveQueryParameters(): void {
        $paginator = new LengthAwarePaginator(
            vec[new Post(shape('id' => 2, 'title' => 'Laravel Nova'))],
            3,
            1,
            2,
        );

        $response = PostCollectionResource::make($paginator)
            ->withQuery(dict['author' => 'Taylor'])
            ->toResponse(self::request(dict[
                'framework' => 'laravel',
                'author' => 'Otwell',
                'page' => '2',
            ]));

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict[
                'data' => vec[dict['id' => 2, 'title' => 'Laravel Nova']],
                'links' => dict[
                    'first' => '/?author=Taylor&page=1',
                    'last' => '/?author=Taylor&page=3',
                    'prev' => '/?author=Taylor&page=1',
                    'next' => '/?author=Taylor&page=3',
                ],
                'meta' => dict[
                    'current_page' => 2,
                    'from' => 2,
                    'last_page' => 3,
                    'path' => '/',
                    'per_page' => 1,
                    'to' => 2,
                    'total' => 3,
                ],
            ],
            $response,
        );
    }

    public function testCursorPaginatorReceiveLinks(): void {
        $response = (new PostCollectionResource(self::cursorPaginator()))
            ->toResponse(self::request());

        $cursor = (new Cursor(dict['id' => 5]))->encode();
        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict[
                'data' => vec[dict['id' => 5, 'title' => 'Test Title']],
                'links' => dict[
                    'first' => null,
                    'last' => null,
                    'prev' => null,
                    'next' => '/?cursor='.$cursor,
                ],
                'meta' => dict[
                    'path' => '/',
                    'per_page' => 1,
                    'next_cursor' => $cursor,
                    'prev_cursor' => null,
                ],
            ],
            $response,
        );
    }

    public function testCursorPaginatorResourceCanPreserveQueryParameters(
    ): void {
        $response = PostCollectionResource::make(self::cursorPaginator())
            ->preserveQuery()
            ->toResponse(
                self::request(
                    dict['framework' => 'laravel', 'author' => 'Otwell'],
                ),
            );

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict[
                'data' => vec[dict['id' => 5, 'title' => 'Test Title']],
                'links' => dict[
                    'first' => null,
                    'last' => null,
                    'prev' => null,
                    'next' => '/?framework=laravel&author=Otwell&cursor='.
                        (new Cursor(dict['id' => 5]))->encode(),
                ],
                'meta' => dict['path' => '/', 'per_page' => 1],
            ],
            $response,
        );
    }

    public function testCursorPaginatorResourceCanReceiveQueryParameters(
    ): void {
        $response = PostCollectionResource::make(self::cursorPaginator())
            ->withQuery(dict['author' => 'Taylor'])
            ->toResponse(
                self::request(
                    dict['framework' => 'laravel', 'author' => 'Otwell'],
                ),
            );

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict[
                'data' => vec[dict['id' => 5, 'title' => 'Test Title']],
                'links' => dict[
                    'first' => null,
                    'last' => null,
                    'prev' => null,
                    'next' => '/?author=Taylor&cursor='.
                        (new Cursor(dict['id' => 5]))->encode(),
                ],
                'meta' => dict['path' => '/', 'per_page' => 1],
            ],
            $response,
        );
    }

    public function testToJsonMayBeLeftOffOfCollection(): void {
        $response = (
            new EmptyPostCollectionResource(new LengthAwarePaginator(
                vec[new Post(shape('id' => 5, 'title' => 'Test Title'))],
                10,
                15,
                1,
            ))
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict[
                'data' => vec[
                    dict['id' => 5, 'title' => 'Test Title', 'custom' => true],
                ],
                'links' => dict[
                    'first' => '/?page=1',
                    'last' => '/?page=1',
                    'prev' => null,
                    'next' => null,
                ],
                'meta' => dict[
                    'current_page' => 1,
                    'from' => 1,
                    'last_page' => 1,
                    'path' => '/',
                    'per_page' => 15,
                    'to' => 1,
                    'total' => 10,
                ],
            ],
            $response,
        );
    }

    public function testToJsonMayBeLeftOffOfSingleResource(): void {
        $response = (
            new ReallyEmptyPostResource(new Post(shape(
                'id' => 5,
                'title' => 'Test Title',
            )))
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict['data' => dict['id' => 5, 'title' => 'Test Title']],
            $response,
        );
    }

    public function testOriginalOnResponseIsModelWhenSingleResource(): void {
        $createdPost = new Post(shape('id' => 5, 'title' => 'Test Title'));

        $response = (new ReallyEmptyPostResource($createdPost))
            ->toResponse(self::request());

        self::assertSame($createdPost, $response->getOriginalContent());
    }

    public function testOriginalOnResponseIsCollectionOfModelWhenCollectionResource(
    ): void {
        $createdPosts = vec[
            new Post(shape('id' => 5, 'title' => 'Test Title')),
            new Post(shape('id' => 6, 'title' => 'Test Title 2')),
        ];

        $response = (
            new EmptyPostCollectionResource(
                new LengthAwarePaginator($createdPosts, 10, 15, 1),
            )
        )->toResponse(self::request());

        $original = $response->getOriginalContent();
        self::assertInstanceOf(Collection::class, $original);
        $original as Collection<_, _>;
        foreach ($createdPosts as $post) {
            self::assertTrue(C\contains($original->all(), $post));
        }
    }

    public function testCollectionResourceWithPaginationInformation(): void {
        $posts = vec[new Post(shape('id' => 5, 'title' => 'Test Title'))];

        $response = (
            new PostCollectionResourceWithPaginationInformation(
                new LengthAwarePaginator($posts, 10, 1, 1),
            )
        )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict[
                'data' => vec[dict['id' => 5, 'title' => 'Test Title']],
                'current_page' => 1,
                'per_page' => 1,
                'total_page' => 10,
                'total' => 10,
            ],
            $response,
        );
    }

    public function testResourceWithPaginationInformation(): void {
        $posts = vec[new Post(shape('id' => 5, 'title' => 'Test Title'))];

        $response =
            PostResourceWithAnonymousResourceCollectionWithPaginationInformation::collection(
                new LengthAwarePaginator($posts, 10, 1, 1),
            )->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertJson(
            dict[
                'data' => vec[dict['id' => 5, 'title' => 'Test Title']],
                'current_page' => 1,
                'per_page' => 1,
                'total_page' => 10,
                'total' => 10,
            ],
            $response,
        );
    }

    public function testCollectionResourcesAreCountable(): void {
        $posts = new Collection(vec[
            new Post(shape('id' => 1, 'title' => 'Test title')),
            new Post(shape('id' => 2, 'title' => 'Test title 2')),
        ]);

        $collection = new PostCollectionResource($posts);

        self::assertSame(2, $collection->count());
        self::assertCount(2, $collection);
    }

    public function testKeysArePreservedIfTheResourceIsFlaggedToPreserveKeys(
    ): void {
        $data = dict[
            'authorBook' => dict[
                'byId' => dict[
                    1 => dict['id' => 1, 'authorId' => 5, 'bookId' => 22],
                    2 => dict['id' => 2, 'authorId' => 5, 'bookId' => 15],
                    3 => dict['id' => 3, 'authorId' => 42, 'bookId' => 12],
                ],
                'allIds' => vec[1, 2, 3],
            ],
        ];

        $response = (new ResourceWithPreservedKeys($data))
            ->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertSame(
            '{"data":{"authorBook":{"byId":{"1":{"id":1,"authorId":5,"bookId":22},"2":{"id":2,"authorId":5,"bookId":15},"3":{"id":3,"authorId":42,"bookId":12}},"allIds":[1,2,3]}}}',
            $response->getContent(),
        );
    }

    public function testKeysArePreservedInAnAnonymousCollectionIfTheResourceIsFlaggedToPreserveKeys(
    ): void {
        $data = dict[
            1 => dict['id' => 1, 'authorId' => 5, 'bookId' => 22],
            2 => dict['id' => 2, 'authorId' => 5, 'bookId' => 15],
            3 => dict['id' => 3, 'authorId' => 42, 'bookId' => 12],
        ];

        $response = ResourceWithPreservedKeys::collection(new Collection($data))
            ->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertSame(
            '{"data":{"1":{"id":1,"authorId":5,"bookId":22},"2":{"id":2,"authorId":5,"bookId":15},"3":{"id":3,"authorId":42,"bookId":12}}}',
            $response->getContent(),
        );
    }

    public function testKeysArePreservedInAnAnonymousCollectionUsingPreserveKeysMethod(
    ): void {
        $data = new Collection(dict[
            1 => dict['id' => 1, 'title' => 'Test'],
            2 => dict['id' => 2, 'title' => 'Test 2'],
        ]);

        $response = ArrayResource::collection($data)
            ->preserveKeys()
            ->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertSame(
            '{"data":{"1":{"id":1,"title":"Test"},"2":{"id":2,"title":"Test 2"}}}',
            $response->getContent(),
        );
    }

    public function testKeysArePreservedWithThePreserveKeysAttribute(): void {
        $data = new Collection(dict[
            1 => dict['id' => 1],
            2 => dict['id' => 2],
        ]);

        $response = ResourceWithPreserveKeysAttribute::collection($data)
            ->toResponse(self::request());

        self::assertSame(
            '{"data":{"1":{"id":1},"2":{"id":2}}}',
            $response->getContent(),
        );
    }

    public function testLeadingMergeKeyedValueIsMergedCorrectly(): void {
        $results = self::filter()->work(vec[
            new MergeValue(dict['name' => 'mohamed', 'location' => 'hurghada']),
        ]);

        self::assertEquals(
            dict['name' => 'mohamed', 'location' => 'hurghada'],
            $results,
        );
    }

    public function testLeadingMergeKeyedValueIsMergedCorrectlyWhenFirstValueIsMissing(
    ): void {
        $results = self::filter()->work(vec[
            new MergeValue(dict[
                0 => new MissingValue(),
                'name' => 'mohamed',
                'location' => 'hurghada',
            ]),
        ]);

        self::assertEquals(
            dict['name' => 'mohamed', 'location' => 'hurghada'],
            $results,
        );
    }

    public function testLeadingMergeValueIsMergedCorrectly(): void {
        $results = self::filter()->work(vec[
            new MergeValue(vec['First', 'Second']),
            'Taylor',
            'Mohamed',
            new MergeValue(vec['Adam', 'Matt']),
            'Jeffrey',
            new MergeValue(vec['Abigail', 'Lydia']),
        ]);

        self::assertEquals(
            vec[
                'First',
                'Second',
                'Taylor',
                'Mohamed',
                'Adam',
                'Matt',
                'Jeffrey',
                'Abigail',
                'Lydia',
            ],
            $results,
        );
    }

    public function testMergeValuesMayBeMissing(): void {
        $filter = self::filter();
        $results = $filter->work(vec[
            new MergeValue(vec['First', 'Second']),
            'Taylor',
            'Mohamed',
            $filter->mergeWhenFor(false, vec['Adam', 'Matt']),
            'Jeffrey',
            new MergeValue(vec['Abigail', 'Lydia']),
        ]);

        self::assertEquals(
            vec[
                'First',
                'Second',
                'Taylor',
                'Mohamed',
                'Jeffrey',
                'Abigail',
                'Lydia',
            ],
            $results,
        );
    }

    public function testInitialMergeValuesMayBeMissing(): void {
        $filter = self::filter();
        $results = $filter->work(vec[
            $filter->mergeWhenFor(false, vec['First', 'Second']),
            'Taylor',
            'Mohamed',
            $filter->mergeWhenFor(true, vec['Adam', 'Matt']),
            'Jeffrey',
            new MergeValue(vec['Abigail', 'Lydia']),
        ]);

        self::assertEquals(
            vec[
                'Taylor',
                'Mohamed',
                'Adam',
                'Matt',
                'Jeffrey',
                'Abigail',
                'Lydia',
            ],
            $results,
        );
    }

    public function testMergeValueCanMergeJsonSerializable(): void {
        $postResource = new PostResource(
            new Post(shape('id' => 1, 'title' => 'Test Title 1')),
        );

        $results = self::filter()->work(vec[new MergeValue($postResource)]);

        self::assertEquals(
            dict['id' => 1, 'title' => 'Test Title 1', 'custom' => true],
            $results,
        );
    }

    public function testMergeValueCanMergeCollectionOfJsonSerializable(): void {
        $posts = new Collection(vec[
            new Post(shape('id' => 1, 'title' => 'Test title 1')),
            new Post(shape('id' => 2, 'title' => 'Test title 2')),
        ]);

        $results = self::filter()->work(vec[
            new MergeValue(PostResource::collection($posts)),
        ]);

        self::assertEquals(
            vec[
                dict['id' => 1, 'title' => 'Test title 1', 'custom' => true],
                dict['id' => 2, 'title' => 'Test title 2', 'custom' => true],
            ],
            $results,
        );
    }

    public function testAllMergeValuesMayBeMissing(): void {
        $filter = self::filter();
        $results = $filter->work(vec[
            $filter->mergeWhenFor(false, vec['First', 'Second']),
            'Taylor',
            'Mohamed',
            $filter->mergeWhenFor(false, vec['Adam', 'Matt']),
            'Jeffrey',
            $filter->mergeWhenFor(false, vec['Abigail', 'Lydia']),
        ]);

        self::assertEquals(vec['Taylor', 'Mohamed', 'Jeffrey'], $results);
    }

    public function testMergeValuesMayFallbackToDefaults(): void {
        $filter = self::filter();
        $results = $filter->work(vec[
            $filter->mergeUnlessFor(
                false,
                vec['Taylor', 'Mohamed'],
                vec['First', 'Second'],
            ),
            $filter->mergeWhenFor(
                false,
                vec['Adam', 'Matt'],
                vec['Abigail', 'Lydia'],
            ),
            'Jeffrey',
        ]);

        self::assertEquals(
            vec['Taylor', 'Mohamed', 'Abigail', 'Lydia', 'Jeffrey'],
            $results,
        );
    }

    public function testNestedMerges(): void {
        $filter = self::filter();
        $results = $filter->work(vec[
            $filter->mergeWhenFor(true, vec[vec['Something']]),
            vec[
                $filter->mergeWhenFor(
                    true,
                    vec['First', $filter->mergeWhenFor(true, vec['Second'])],
                ),
                'Third',
            ],
            vec['Fourth'],
        ]);

        self::assertEquals(
            vec[
                vec['Something'],
                vec['First', 'Second', 'Third'],
                vec['Fourth'],
            ],
            $results,
        );
    }

    public function testTheResourceCanBeAnArray(): void {
        self::assertJsonResourceResponse(
            dict[
                'user@example.com' => 'John',
                'admin@example.com' => 'Hank',
            ],
            dict[
                'data' => dict[
                    'user@example.com' => 'John',
                    'admin@example.com' => 'Hank',
                ],
            ],
        );
    }

    public function testItWillReturnAsAnArrayWhenStringKeysAreStripped(): void {
        self::assertJsonResourceResponse(
            dict[1 => 'John', 2 => 'Hank', 'foo' => new MissingValue()],
            dict['data' => vec['John', 'Hank']],
        );
        self::assertJsonResourceResponse(
            dict[1 => 'John', 'foo' => new MissingValue(), 3 => 'Hank'],
            dict['data' => vec['John', 'Hank']],
        );
        self::assertJsonResourceResponse(
            dict['foo' => new MissingValue(), 2 => 'John', 3 => 'Hank'],
            dict['data' => vec['John', 'Hank']],
        );
    }

    public function testItStripsNumericKeys(): void {
        self::assertJsonResourceResponse(
            dict[0 => 'John', 1 => 'Hank'],
            dict['data' => vec['John', 'Hank']],
        );
        self::assertJsonResourceResponse(
            dict[0 => 'John', 1 => 'Hank', 3 => 'Bill'],
            dict['data' => vec['John', 'Hank', 'Bill']],
        );
        self::assertJsonResourceResponse(
            dict[5 => 'John', 6 => 'Hank'],
            dict['data' => vec['John', 'Hank']],
        );
    }

    public function testItWontKeysIfAnyOfThemAreStrings(): void {
        self::assertJsonResourceResponse(
            dict[5 => 'John', 6 => 'Hank', 'a' => 'Bill'],
            dict['data' => dict['5' => 'John', '6' => 'Hank', 'a' => 'Bill']],
        );
        self::assertJsonResourceResponse(
            dict[0 => 10, 1 => 20, 'total' => 30],
            dict['data' => dict['0' => 10, '1' => 20, 'total' => 30]],
        );
    }

    public function testResourceSkipsWrappingWhenDataKeyExists(): void {
        $resource = new ArrayResource(
            dict['id' => 5, 'title' => 'Test', 'data' => 'some data'],
        );

        $response = $resource->toResponse(self::request());

        self::assertEquals(
            dict['id' => 5, 'title' => 'Test', 'data' => 'some data'],
            $response->getData(),
        );
    }

    public function testResourceWrapsWhenDataKeyDoesNotExist(): void {
        $resource = new ArrayResource(dict['id' => 5, 'title' => 'Test']);

        $response = $resource->toResponse(self::request());

        self::assertEquals(
            dict['data' => dict['id' => 5, 'title' => 'Test']],
            $response->getData(),
        );
    }

    public function testResourceCanOverridesWrapping(): void {
        $resource = new ResultsResource(
            dict['id' => 5, 'title' => 'Test', 'data' => 'some data'],
        );
        JsonResource::flushState();

        $response = $resource->toResponse(self::request());

        self::assertEquals(
            dict[
                'results' => dict[
                    'id' => 5,
                    'title' => 'Test',
                    'data' => 'some data',
                ],
            ],
            $response->getData(),
        );
    }

    public function testResourceCollectionCanOverridesWrapping(): void {
        $resource = new ResultsCollection(vec[
            new UnwrappedResource(
                dict['id' => 5, 'title' => 'Test', 'data' => 'some data'],
            ),
        ]);
        JsonResource::flushState();

        $response = $resource->toResponse(self::request());

        self::assertEquals(
            dict[
                'results' => vec[
                    dict['id' => 5, 'title' => 'Test', 'data' => 'some data'],
                ],
            ],
            $response->getData(),
        );
    }

    public function testPaginatedResourceCollectionCanOverridesWrapping(
    ): void {
        $resource = new ResultsCollection(new LengthAwarePaginator(
            vec[
                new UnwrappedResource(
                    dict['id' => 5, 'title' => 'Test', 'data' => 'some data'],
                ),
            ],
            10,
            2,
        ));
        JsonResource::flushState();

        $response = $resource->toResponse(self::request());

        $content = $response->getData() as dict<_, _>;
        self::assertArrayHasKey('results', $content);
        self::assertArrayHasKey('links', $content);
        self::assertArrayHasKey('meta', $content);
        self::assertCount(1, $content['results'] ?? null);
        self::assertEquals(
            vec[dict['id' => 5, 'title' => 'Test', 'data' => 'some data']],
            $content['results'] ?? null,
        );
    }

    public function testEmptyPaginatedResourceCollectionCanOverridesWrapping(
    ): void {
        $resource =
            new ResultsCollection(new LengthAwarePaginator(vec[], 10, 2));
        JsonResource::flushState();

        $response = $resource->toResponse(self::request());

        $content = $response->getData() as dict<_, _>;
        self::assertArrayHasKey('results', $content);
        self::assertArrayHasKey('links', $content);
        self::assertArrayHasKey('meta', $content);
        self::assertCount(0, $content['results'] ?? null);
    }

    public function testResourceForceWrapOverridesDataKeyCheck(): void {
        $resource = new ForceWrappedResource(
            dict['id' => 5, 'title' => 'Test', 'data' => 'some data'],
        );

        $response = $resource->toResponse(self::request());

        self::assertEquals(
            dict[
                'data' => dict[
                    'id' => 5,
                    'title' => 'Test',
                    'data' => 'some data',
                ],
            ],
            $response->getData(),
        );
    }

    public function testWrapAndWithoutWrappingSetTheDefaultWrapper(): void {
        ArrayResource::wrap('items');
        self::assertEquals(
            dict['items' => dict['id' => 5]],
            (new ArrayResource(dict['id' => 5]))->toResponse(self::request())
                ->getData(),
        );

        ArrayResource::withoutWrapping();
        self::assertEquals(
            dict['id' => 5],
            (new ArrayResource(dict['id' => 5]))->toResponse(self::request())
                ->getData(),
        );
    }

    public function testCollectsAttributeNamesTheCollectedResource(): void {
        $collection = new PostCollectionResourceUsingAttribute(vec[
            new Post(shape('id' => 5, 'title' => 'Test Title')),
        ]);

        self::assertInstanceOf(
            PostResource::class,
            $collection->collection?->first(),
        );
        self::assertExactJson(
            dict[
                'data' => vec[
                    dict['id' => 5, 'title' => 'Test Title', 'custom' => true],
                ],
            ],
            $collection->toResponse(self::request()),
        );
    }

    public function testMakeChecksTheValueAgainstTheResourceType(): void {
        self::assertThrows(
            \TypeAssertionException::class,
            () ==> PostResource::make('not a post'),
        );
    }

    public function testJsonSerializeUsesTheContainerRequest(): void {
        $resource = new PostResource(
            new Post(shape('id' => 5, 'title' => 'Test Title')),
        );

        self::assertSame(
            '[{"id":5,"title":"Test Title","custom":true}]',
            \json_encode(vec[$resource]),
        );
    }

    private static function assertJsonResourceResponse(
        dict<arraykey, mixed> $data,
        dict<arraykey, mixed> $expectedJson,
    ): void {
        $response = (new ArrayResource($data))->toResponse(self::request());

        self::assertSame(200, $response->getStatusCode());
        self::assertExactJson($expectedJson, $response);
    }

    private static function filter(): FilteringResource {
        return new FilteringResource(null);
    }

    private static function cursorPaginator(): CursorPaginator<Post> {
        return new CursorPaginator(
            vec[
                new Post(shape('id' => 5, 'title' => 'Test Title')),
                new Post(shape('id' => 6, 'title' => 'Hello')),
            ],
            1,
            null,
            shape(
                'parameters' => vec['id'],
                'parameterResolver' => $post ==> dict['id' => $post->id],
            ),
        );
    }

    private static function request(
        dict<arraykey, mixed> $query = dict[],
    ): Request {
        return new Request(
            'GET',
            '/',
            '',
            dict['accept' => 'application/json'],
            dict[],
            $query,
        );
    }

    private static function relUser(Connection $db): Models\RelUser {
        return new Models\RelUser($db, shape(
            'id' => 1,
            'email' => 'jrrmartin@example.com',
            'country_id' => 0,
            'position_id' => 0,
        ));
    }

    private static function relPost(Connection $db): Models\RelPost {
        return new Models\RelPost(
            $db,
            shape('id' => 5, 'user_id' => 1, 'title' => 'Test Title'),
        );
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await relation_database();
        await Models\RelUser::create(
            shape(
                'id' => 1,
                'email' => 'jrrmartin@example.com',
                'country_id' => 0,
                'position_id' => 0,
            ),
            $db,
        );
        await Models\RelPost::create(
            shape('id' => 5, 'user_id' => 1, 'title' => 'Test Title'),
            $db,
        );
        await Models\RelPost::create(
            shape('id' => 6, 'user_id' => 1, 'title' => 'Hello'),
            $db,
        );
        return $db;
    }

    // assertExactJson: the decoded data equals the expected data.
    private static function assertExactJson(
        mixed $expected,
        JsonResponse $response,
    ): void {
        self::assertEquals($expected, $response->getData());
    }

    // assertJson: every expected key is present with a matching value.
    private static function assertJson(
        mixed $expected,
        JsonResponse $response,
    ): void {
        self::assertJsonSubset($expected, $response->getData(), 'data');
    }

    private static function assertJsonSubset(
        mixed $expected,
        mixed $actual,
        string $path,
    ): void {
        if ($expected is KeyedContainer<_, _>) {
            if (!($actual is KeyedContainer<_, _>))
                self::fail($path.' is not an array');
            foreach ($expected as $key => $value) {
                $child = $path.'.'.(string)$key;
                if (!C\contains_key($actual, $key))
                    self::fail($child.' is missing');
                self::assertJsonSubset($value, $actual[$key], $child);
            }
            return;
        }
        if ($expected !== $actual)
            self::fail(Str\format(
                '%s is %s, not %s',
                $path,
                (string)\json_encode($actual),
                (string)\json_encode($expected),
            ));
    }
}

final class ResultsResource extends JsonResource {
    <<__Override>>
    public function wrapper(): ?string {
        return 'results';
    }

    <<__Override>>
    public function forcesWrapping(): bool {
        return true;
    }
}

final class UnwrappedResource extends JsonResource {
    <<__Override>>
    public function wrapper(): ?string {
        return null;
    }
}

final class ResultsCollection extends ResourceCollection {
    <<__Override>>
    public function wrapper(): ?string {
        return 'results';
    }
}

final class ForceWrappedResource extends JsonResource {
    <<__Override>>
    public function forcesWrapping(): bool {
        return true;
    }
}

<<__EntryPoint>>
async function laravel_integration_http_resource_test(): Awaitable<void> {
    await (new ResourceTest())->run();
}
