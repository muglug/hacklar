namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\NamespacedItemResolver;

/**
 * Port of laravel/framework tests/Support/SupportNamespacedItemResolverTest.php.
 * Every test is ported. testParsedItemsAreCached's PHPUnit mock, which
 * expects parseBasicSegments and parseNamespacedSegments never to be
 * called, is NamespacedItemResolverWithoutParsing, whose overrides fail
 * when called.
 */
final class SupportNamespacedItemResolverTest extends TestCase {
    public function testResolution(): void {
        $r = new NamespacedItemResolver();

        self::assertEquals(
            vec['foo', 'bar', 'baz'],
            $r->parseKey('foo::bar.baz'),
        );
        self::assertEquals(vec['foo', 'bar', null], $r->parseKey('foo::bar'));
        self::assertEquals(vec[null, 'bar', 'baz'], $r->parseKey('bar.baz'));
        self::assertEquals(vec[null, 'bar', null], $r->parseKey('bar'));
    }

    public function testParsedItemsAreCached(): void {
        $r = new NamespacedItemResolverWithoutParsing();
        $r->setParsedKey('foo.bar', vec['foo']);

        self::assertEquals(vec['foo'], $r->parseKey('foo.bar'));
    }

    public function testParsedItemsMayBeFlushed(): void {
        $r = new NamespacedItemResolver();
        $r->setParsedKey('foo.bar', vec['stale']);
        $r->flushParsedKeys();

        self::assertEquals(vec[null, 'foo', 'bar'], $r->parseKey('foo.bar'));
    }
}

final class NamespacedItemResolverWithoutParsing
    extends NamespacedItemResolver {
    <<__Override>>
    protected function parseBasicSegments(
        vec<string> $_segments,
    ): vec<?string> {
        throw new \Exception('parseBasicSegments should not be called.');
    }

    <<__Override>>
    protected function parseNamespacedSegments(string $_key): vec<?string> {
        throw new \Exception('parseNamespacedSegments should not be called.');
    }
}

<<__EntryPoint>>
async function laravel_support_namespaced_item_resolver_test(
): Awaitable<void> {
    await (new SupportNamespacedItemResolverTest())->run();
}
