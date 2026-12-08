namespace Hacklar\Test\Laravel\Pagination;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Attributes\UseResource;
use type Illuminate\Http\Resources\Json\JsonResource;
use type Illuminate\Pagination\LengthAwarePaginator;

/**
 * Port of laravel/framework tests/Pagination/PaginatorResourceTest.php.
 *
 * The paginator is final, so LengthAwarePaginator stands in for
 * Laravel's subclass, and the items are plain objects rather than
 * fixture models. Hack cannot construct a class from its guessed name,
 * so testItCanGuessResourceWhenNotProvided reads the item's UseResource
 * attribute instead of aliasing the guessed class.
 */
final class PaginatorResourceTest extends TestCase {
    public function testItCanTransformToExplicitResource(): void {
        $paginator = new LengthAwarePaginator(
            vec[new PaginatorResourceTestModel()],
            1,
            1,
            1,
        );

        $resource = $paginator->toResourceCollection(
            PaginatorResourceTestResource::class,
        );

        self::assertInstanceOf(JsonResource::class, $resource);
    }

    public function testItThrowsExceptionWhenResourceCannotBeFound(): void {
        $paginator = new LengthAwarePaginator(
            vec[new PaginatorResourceTestModel()],
            1,
            1,
            1,
        );

        self::assertThrows(
            \LogicException::class,
            () ==> $paginator->toResourceCollection(),
            'Failed to find resource class for model ['.
            nameof PaginatorResourceTestModel.
            '].',
        );
    }

    public function testItCanGuessResourceWhenNotProvided(): void {
        $paginator = new LengthAwarePaginator(
            vec[new PaginatorResourceTestAttributedModel()],
            1,
            1,
            1,
        );

        $resource = $paginator->toResourceCollection();

        self::assertInstanceOf(JsonResource::class, $resource);
        self::assertSame(
            PaginatorResourceTestResource::class,
            $resource->collects,
        );
    }
}

final class PaginatorResourceTestResource extends JsonResource {}

final class PaginatorResourceTestModel {}

<<UseResource(PaginatorResourceTestResource::class)>>
final class PaginatorResourceTestAttributedModel {}

<<__EntryPoint>>
async function laravel_pagination_paginator_resource_test(): Awaitable<void> {
    await (new PaginatorResourceTest())->run();
}
