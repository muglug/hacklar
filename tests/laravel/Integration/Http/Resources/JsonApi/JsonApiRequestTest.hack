namespace Hacklar\Test\Laravel\Integration\Http\Resources\JsonApi;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Request;
use type Illuminate\Http\Resources\JsonApi\{JsonApiRequest, JsonApiResource};

/**
 * Port of laravel/framework
 * tests/Integration/Http/Resources/JsonApi/JsonApiRequestTest.php.
 *
 * JsonApiRequest wraps a request (Request is final here), so
 * JsonApiRequest::create() is a JsonApiRequest over Request::create().
 */
final class JsonApiRequestTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        JsonApiResource::flushState();
    }

    private static function request(
        dict<string, mixed> $query,
    ): JsonApiRequest {
        return new JsonApiRequest(Request::create(
            C\is_empty($query) ? '/' : '/?'.\http_build_query($query),
        ));
    }

    public function testItCanResolveSparseFields(): void {
        $request = self::request(dict[
            'fields' => dict['users' => 'name,email', 'teams' => 'name'],
        ]);

        self::assertSame(vec['name', 'email'], $request->sparseFields('users'));
        self::assertSame(vec['name'], $request->sparseFields('teams'));
        self::assertSame(vec[], $request->sparseFields('posts'));
    }

    public function testItCanResolveEmptySparseFields(): void {
        $request = self::request(dict[]);

        self::assertSame(vec[], $request->sparseFields('users'));
        self::assertSame(vec[], $request->sparseFields('teams'));
        self::assertSame(vec[], $request->sparseFields('posts'));
    }

    public function testItCanDetermineIfSparseFieldsetWasProvided(): void {
        $request = self::request(dict['fields' => dict['users' => '']]);

        self::assertTrue($request->hasSparseFieldset('users'));
        self::assertFalse($request->hasSparseFieldset('posts'));
    }

    public function testItIgnoresNonStringSparseFields(): void {
        $request = self::request(dict[
            'fields' => dict['users' => vec['name', 'email']],
        ]);

        self::assertSame(vec[], $request->sparseFields('users'));
        self::assertTrue($request->hasSparseFieldset('users'));
    }

    public function testItCanResolveSparseIncluded(): void {
        $request = self::request(dict[
            'include' =>
                'teams,posts.author,posts.comments,profile.user.profile',
        ]);

        self::assertSame(
            vec['teams', 'posts', 'profile'],
            $request->sparseIncluded(),
        );
        self::assertSame(vec[], $request->sparseIncluded('teams'));
        self::assertSame(
            vec['author', 'comments'],
            $request->sparseIncluded('posts'),
        );
        self::assertSame(
            vec['user.profile'],
            $request->sparseIncluded('profile'),
        );
    }

    public function testItCanREsolveSparseIncludedWithMaxRelationshipNesting(
    ): void {
        JsonApiResource::maxRelationshipDepth(2);

        $request = self::request(dict[
            'include' =>
                'teams,posts.author,posts.comments,profile.user.profile',
        ]);

        self::assertSame(
            vec['teams', 'posts', 'profile'],
            $request->sparseIncluded(),
        );
        self::assertSame(vec[], $request->sparseIncluded('teams'));
        self::assertSame(
            vec['author', 'comments'],
            $request->sparseIncluded('posts'),
        );
        self::assertSame(vec['user'], $request->sparseIncluded('profile'));
    }

    public function testItDropsNestedSparseIncludedWithZeroMaxRelationshipNesting(
    ): void {
        JsonApiResource::maxRelationshipDepth(0);

        $request = self::request(dict[
            'include' => 'teams,posts.author,profile.user.profile',
        ]);

        self::assertSame(
            vec['teams', 'posts', 'profile'],
            $request->sparseIncluded(),
        );
        self::assertSame(vec[], $request->sparseIncluded('teams'));
        self::assertSame(vec[], $request->sparseIncluded('posts'));
        self::assertSame(vec[], $request->sparseIncluded('profile'));
    }

    public function testItCanResolveEmptySparseIncluded(): void {
        self::assertSame(vec[], self::request(dict[])->sparseIncluded());
    }

    public function testItIgnoresNonStringSparseIncluded(): void {
        $request = self::request(dict['include' => vec['teams', 'posts']]);

        self::assertSame(vec[], $request->sparseIncluded());
        self::assertSame(vec[], $request->sparseIncluded('teams'));
    }
}

<<__EntryPoint>>
async function laravel_integration_http_resources_json_api_request_test(
): Awaitable<void> {
    await (new JsonApiRequestTest())->run();
}
