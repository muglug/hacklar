namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Attributes\UseResource;
use type Illuminate\Http\Resources\Json\JsonResource;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentResourceModelTest.php.
 *
 * The fixture models extend the generated DbtNsUser.
 *
 * Hack-forced differences:
 * - guessResourceName() lists Laravel's candidates under the model's
 *   namespace; the generated models live in App\Models, so the names are
 *   App\Http\Resources\....
 *
 * Left out:
 * - testItCanGuessResourceWhenNotProvided and ...WithNonResourceSuffix:
 *   they class_alias() a resource into the guessed name, and Hack cannot
 *   construct a class from a guessed name; toResource() reads the
 *   UseResource attribute or takes the class.
 */
final class DatabaseEloquentResourceModelTest extends TestCase {
    public async function testItCanTransformToExplicitResource(
    ): Awaitable<void> {
        $model = new ResourceTestResourceModel(
            await SQLiteConnector::open(':memory:'),
        );
        $resource = $model->toResource(ResourceTestJsonResource::class);

        self::assertInstanceOf(ResourceTestJsonResource::class, $resource);
        self::assertSame($model, $resource->resource);
    }

    public async function testItThrowsExceptionWhenResourceCannotBeFound(
    ): Awaitable<void> {
        $model = new ResourceTestResourceModel(
            await SQLiteConnector::open(':memory:'),
        );

        self::assertThrows(
            \LogicException::class,
            () ==> $model->toResource(),
            'Failed to find resource class for model ['.
            nameof ResourceTestResourceModel.
            '].',
        );
    }

    public function testItCanGuessResourceName(): void {
        self::assertEquals(
            vec[
                'App\\Http\\Resources\\DbtNsUserResource',
                'App\\Http\\Resources\\DbtNsUser',
            ],
            Models\DbtNsUser::guessResourceName(),
        );
    }

    public async function testItCanTransformToResourceViaUseResourceAttribute(
    ): Awaitable<void> {
        $model = new ResourceTestResourceModelWithUseResourceAttribute(
            await SQLiteConnector::open(':memory:'),
        );
        $resource = $model->toResource();

        self::assertInstanceOf(ResourceTestJsonResource::class, $resource);
        self::assertSame($model, $resource->resource);
    }
}

final class ResourceTestJsonResource extends JsonResource {}

final class ResourceTestResourceModel extends Models\DbtNsUser {}

<<UseResource(ResourceTestJsonResource::class)>>
final class ResourceTestResourceModelWithUseResourceAttribute
    extends Models\DbtNsUser {}

<<__EntryPoint>>
async function laravel_database_eloquent_resource_model_test(
): Awaitable<void> {
    await (new DatabaseEloquentResourceModelTest())->run();
}
