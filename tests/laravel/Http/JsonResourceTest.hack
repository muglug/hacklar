namespace Hacklar\Test\Laravel\Http;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Resources\Json\JsonResource;
use type Illuminate\Http\Resources\MissingValue;
use function Hacklar\Test\Laravel\Database\relation_database;

final class JsonResourceTestUserResource extends JsonResource {
    const type TResource = Models\RelUser;
}

final class JsonResourceTestPlainResource extends JsonResource {}

/**
 * Port of laravel/framework tests/Http/JsonResourceTest.php.
 *
 * testJsonResourceNullAttributes sets null aggregate attributes on an
 * anonymous model; generated models only carry the aggregates a query
 * loads, so the user is loaded withSum() over no posts, which is null.
 * Its whenCounted() and whenExistsLoaded() assertions are left out: a
 * loaded count or existence check is never null (0 and false).
 * testJsonResourceToJsonSucceedsWithPriorErrors needs no request binding,
 * and Hack's json_encode_with_error() does not read json_last_error(), so
 * it checks a prior decode failure does not leak into toJson().
 */
final class JsonResourceTest extends TestCase {
    public async function testJsonResourceNullAttributes(): Awaitable<void> {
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
        $model = await Models\RelUser::query($db)
            ->withSum(#posts, Models\RelPostFields::id)
            ->firstOrFail();

        $resource = new JsonResourceTestUserResource($model);

        self::assertFalse(
            $resource->whenAggregated('posts', 'id', 'sum') is MissingValue,
        );
        self::assertNull($resource->whenAggregated('posts', 'id', 'sum'));
    }

    public function testJsonResourceToJsonSucceedsWithPriorErrors(): void {
        $resource = new JsonResourceTestPlainResource(dict['foo' => 'bar']);

        // Simulate a JSON error.
        $error = null;
        \json_decode_with_error('{', inout $error);
        self::assertNotNull($error);

        self::assertSame('{"foo":"bar"}', $resource->toJson());
    }

    public function testJsonResourceToPrettyPrint(): void {
        $resource = new JsonResourceTestPlainResource(
            dict['foo' => 'bar', 'bar' => 'foo', 'number' => 123],
        );
        $results = $resource->toPrettyJson();
        $expected = $resource->toJson(\JSON_PRETTY_PRINT);

        self::assertSame($expected, $results);
        self::assertStringContainsString("\n", $results);
        self::assertStringContainsString('    ', $results);

        $results = $resource->toPrettyJson(\JSON_NUMERIC_CHECK);
        self::assertStringContainsString("\n", $results);
        self::assertStringContainsString('    ', $results);
        self::assertStringContainsString('"number": 123', $results);
    }
}

<<__EntryPoint>>
async function laravel_http_json_resource_test(): Awaitable<void> {
    await (new JsonResourceTest())->run();
}
