namespace Hacklar\Test\Laravel\JsonSchema;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\JsonSchema\Types\Type;

// A type the serializer does not know, in place of the upstream test's
// anonymous class (Hack has none).
final class SerializerTestUnknownType extends Type {}

/**
 * Port of laravel/framework tests/JsonSchema/SerializerTest.php.
 *
 * Hack has no anonymous classes, so the unknown type is a named class and
 * the message names it. Nothing is left out.
 */
final class SerializerTest extends TestCase {
    public function test_it_does_not_know_how_to_serialize_unknown_types(
    ): void {
        $type = new SerializerTestUnknownType();

        self::assertThrows(
            \RuntimeException::class,
            () ==> $type->toArray(),
            'Unsupported ['.nameof SerializerTestUnknownType.'] type.',
        );
    }
}

<<__EntryPoint>>
async function laravel_json_schema_serializer_test(): Awaitable<void> {
    await (new SerializerTest())->run();
}
