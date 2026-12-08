namespace Hacklar\Test\Laravel\Pagination;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Attributes\UseResource;
use type Illuminate\Http\Resources\Json\JsonResource;
use type Illuminate\Pagination\CursorPaginator;

/**
 * Port of laravel/framework tests/Pagination/CursorResourceTest.php.
 *
 * The paginator is final, so CursorPaginator stands in for
 * Laravel's subclass, and the items are plain objects rather than
 * fixture models. Hack cannot construct a class from its guessed name,
 * so testItCanGuessResourceWhenNotProvided reads the item's UseResource
 * attribute instead of aliasing the guessed class.
 */
final class CursorResourceTest extends TestCase {
    public function testItCanTransformToExplicitResource(): void {
        $paginator = new CursorPaginator(vec[new CursorResourceTestModel()], 1);

        $resource =
            $paginator->toResourceCollection(CursorResourceTestResource::class);

        self::assertInstanceOf(JsonResource::class, $resource);
    }

    public function testItThrowsExceptionWhenResourceCannotBeFound(): void {
        $paginator = new CursorPaginator(vec[new CursorResourceTestModel()], 1);

        self::assertThrows(
            \LogicException::class,
            () ==> $paginator->toResourceCollection(),
            'Failed to find resource class for model ['.
            nameof CursorResourceTestModel.
            '].',
        );
    }

    public function testItCanGuessResourceWhenNotProvided(): void {
        $paginator = new CursorPaginator(
            vec[new CursorResourceTestAttributedModel()],
            1,
        );

        $resource = $paginator->toResourceCollection();

        self::assertInstanceOf(JsonResource::class, $resource);
        self::assertSame(
            CursorResourceTestResource::class,
            $resource->collects,
        );
    }
}

final class CursorResourceTestResource extends JsonResource {}

final class CursorResourceTestModel {}

<<UseResource(CursorResourceTestResource::class)>>
final class CursorResourceTestAttributedModel {}

<<__EntryPoint>>
async function laravel_pagination_cursor_resource_test(): Awaitable<void> {
    await (new CursorResourceTest())->run();
}
