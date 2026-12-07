namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\{Collection, MessageBag};
use namespace HH\Lib\Str;

/**
 * Port of laravel/framework tests/Support/SupportMessageBagTest.php.
 *
 * assertCount on the bag is its count(), (string) $container is
 * __toString(), and assertJsonStringEqualsJsonString compares the
 * decoded documents.
 */
final class SupportMessageBagTest extends TestCase {
    public function testUniqueness(): void {
        $container = new MessageBag();
        $container->add('foo', 'bar');
        $container->add('foo', 'bar');
        $messages = $container->getMessages();
        self::assertEquals(vec['bar'], ($messages['foo'] ?? null));
    }

    public function testMessagesAreAdded(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo', 'bar');
        $container->add('foo', 'baz');
        $container->add('boom', 'bust');
        $messages = $container->getMessages();
        self::assertEquals(vec['bar', 'baz'], ($messages['foo'] ?? null));
        self::assertEquals(vec['bust'], ($messages['boom'] ?? null));
    }

    public function testKeys(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo', 'bar');
        $container->add('foo', 'baz');
        $container->add('boom', 'bust');
        self::assertEquals(vec['foo', 'boom'], $container->keys());
    }

    public function testMessagesMayBeMerged(): void {
        $container = new MessageBag(dict['username' => vec['foo']]);
        $container->merge(dict['username' => vec['bar']]);
        self::assertEquals(
            dict['username' => vec['foo', 'bar']],
            $container->getMessages(),
        );
    }

    public function testMessageBagsCanBeMerged(): void {
        $container = new MessageBag(dict['foo' => vec['bar']]);
        $otherContainer =
            new MessageBag(dict['foo' => vec['baz'], 'bar' => vec['foo']]);
        $container->merge($otherContainer);
        self::assertEquals(
            dict['foo' => vec['bar', 'baz'], 'bar' => vec['foo']],
            $container->getMessages(),
        );
    }

    public function testMessageBagsCanConvertToArrays(): void {
        $container = new MessageBag(dict[
            0 => new Collection(vec['foo', 'bar']),
            1 => new Collection(vec['baz', 'qux']),
        ]);
        self::assertSame(
            dict[0 => vec['foo', 'bar'], 1 => vec['baz', 'qux']],
            $container->getMessages(),
        );
    }

    public function testGetReturnsArrayOfMessagesByKey(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo', 'bar');
        $container->add('foo', 'baz');
        self::assertEquals(vec['bar', 'baz'], $container->get('foo'));
    }

    public function testGetReturnsArrayOfMessagesByImplicitKey(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo.1', 'bar');
        $container->add('foo.2', 'baz');
        self::assertEquals(
            dict['foo.1' => vec['bar'], 'foo.2' => vec['baz']],
            $container->get('foo.*'),
        );
    }

    public function testFirstReturnsSingleMessage(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo', 'bar');
        $container->add('foo', 'baz');
        self::assertSame('bar', $container->first('foo'));
    }

    public function testFirstReturnsEmptyStringIfNoMessagesFound(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        self::assertSame('', $container->first('foo'));
    }

    public function testFirstReturnsSingleMessageFromDotKeys(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('name.first', 'jon');
        $container->add('name.last', 'snow');
        self::assertSame('jon', $container->first('name.*'));
    }

    public function testHasIndicatesExistence(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo', 'bar');
        self::assertTrue($container->has('foo'));
        self::assertFalse($container->has('bar'));
    }

    public function testMissingIndicatesNonExistence(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo', 'bar');
        self::assertFalse($container->missing('foo'));
        self::assertFalse($container->missing(vec['foo', 'baz']));
        self::assertFalse($container->missing('foo', 'baz'));
        self::assertTrue($container->missing('baz'));
        self::assertTrue($container->missing(vec['baz', 'biz']));
        self::assertTrue($container->missing('baz', 'biz'));
    }

    public function testAddIf(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->addIf(true, 'foo', 'bar');
        self::assertTrue($container->has('foo'));

        $container->addIf(false, 'bar', 'biz');
        self::assertFalse($container->has('bar'));
    }

    public function testForget(): void {
        $container = new MessageBag(dict['foo' => 'bar']);
        $container->forget('foo');
        self::assertFalse($container->has('foo'));
    }

    public function testHasWithKeyNull(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo', 'bar');
        self::assertTrue($container->has(null));
    }

    public function testHasAnyIndicatesExistence(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        self::assertFalse($container->hasAny());
        $container->add('foo', 'bar');
        $container->add('bar', 'foo');
        $container->add('boom', 'baz');
        self::assertTrue($container->hasAny(vec['foo', 'bar']));
        self::assertTrue($container->hasAny('foo', 'bar'));
        self::assertTrue($container->hasAny(vec['boom', 'baz']));
        self::assertTrue($container->hasAny('boom', 'baz'));
        self::assertFalse($container->hasAny(vec['baz']));
        self::assertFalse($container->hasAny('baz'));
        self::assertFalse($container->hasAny('baz', 'biz'));
    }

    public function testHasAnyWithKeyNull(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo', 'bar');
        self::assertTrue($container->hasAny(null));
    }

    public function testHasIndicatesExistenceOfAllKeys(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo', 'bar');
        $container->add('bar', 'foo');
        $container->add('boom', 'baz');
        self::assertTrue($container->has(vec['foo', 'bar', 'boom']));
        self::assertFalse($container->has(vec['foo', 'bar', 'boom', 'baz']));
        self::assertFalse($container->has(vec['foo', 'baz']));
    }

    public function testHasIndicatesNoneExistence(): void {
        $container = new MessageBag();
        $container->setFormat(':message');

        self::assertFalse($container->has('foo'));
    }

    public function testAllReturnsAllMessages(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo', 'bar');
        $container->add('boom', 'baz');
        self::assertEquals(vec['bar', 'baz'], $container->all());
    }

    public function testFormatIsRespected(): void {
        $container = new MessageBag();
        $container->setFormat('<p>:message</p>');
        $container->add('foo', 'bar');
        $container->add('boom', 'baz');
        self::assertSame('<p>bar</p>', $container->first('foo'));
        self::assertEquals(vec['<p>bar</p>'], $container->get('foo'));
        self::assertEquals(vec['<p>bar</p>', '<p>baz</p>'], $container->all());
        self::assertSame('bar', $container->first('foo', ':message'));
        self::assertEquals(vec['bar'], $container->get('foo', ':message'));
        self::assertEquals(vec['bar', 'baz'], $container->all(':message'));

        $container->setFormat(':key :message');
        self::assertSame('foo bar', $container->first('foo'));
    }

    public function testUnique(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo', 'bar');
        $container->add('foo2', 'bar');
        $container->add('boom', 'baz');
        self::assertEquals(dict[0 => 'bar', 2 => 'baz'], $container->unique());
    }

    public function testMessageBagReturnsCorrectArray(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo', 'bar');
        $container->add('boom', 'baz');

        self::assertEquals(
            dict['foo' => vec['bar'], 'boom' => vec['baz']],
            $container->toArray(),
        );
    }

    public function testMessageBagReturnsExpectedJson(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo', 'bar');
        $container->add('boom', 'baz');

        self::assertSame(
            '{"foo":["bar"],"boom":["baz"]}',
            $container->toJson(),
        );
    }

    public function testMessageBagReturnsExpectedPrettyJson(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo', 'bar');
        $container->add('boom', 'baz');
        $container->add('baz', '123');
        $results = $container->toPrettyJson();
        $expected = $container->toJson(\JSON_PRETTY_PRINT);

        self::assertEquals(\json_decode($expected), \json_decode($results));
        self::assertSame($expected, $results);
        self::assertTrue(Str\contains($results, "\n"));
        self::assertTrue(Str\contains($results, '    '));
        self::assertTrue(Str\contains($results, '"123"'));

        $results = $container->toPrettyJson(\JSON_NUMERIC_CHECK);
        self::assertTrue(Str\contains($results, "\n"));
        self::assertTrue(Str\contains($results, '    '));
        self::assertTrue(Str\contains($results, '123'));
        self::assertFalse(Str\contains($results, '"123"'));
    }

    public function testCountReturnsCorrectValue(): void {
        $container = new MessageBag();
        self::assertSame(0, $container->count());

        $container->add('foo', 'bar');
        $container->add('foo', 'baz');
        $container->add('boom', 'baz');

        self::assertSame(3, $container->count());
    }

    public function testCountable(): void {
        $container = new MessageBag();
        $container->add('foo', 'bar');
        $container->add('boom', 'baz');

        self::assertSame(2, $container->count());
    }

    public function testConstructor(): void {
        $messageBag = new MessageBag(
            dict['country' => 'Azerbaijan', 'capital' => 'Baku'],
        );
        self::assertEquals(
            dict['country' => vec['Azerbaijan'], 'capital' => vec['Baku']],
            $messageBag->getMessages(),
        );
    }

    public function testFirstFindsMessageForWildcardKey(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        $container->add('foo.bar', 'baz');
        self::assertSame('baz', $container->first('foo.*'));
    }

    public function testIsEmptyTrue(): void {
        $container = new MessageBag();
        self::assertTrue($container->isEmpty());
    }

    public function testIsEmptyFalse(): void {
        $container = new MessageBag();
        $container->add('foo.bar', 'baz');
        self::assertFalse($container->isEmpty());
    }

    public function testIsNotEmptyTrue(): void {
        $container = new MessageBag();
        $container->add('foo.bar', 'baz');
        self::assertTrue($container->isNotEmpty());
    }

    public function testIsNotEmptyFalse(): void {
        $container = new MessageBag();
        self::assertFalse($container->isNotEmpty());
    }

    public function testToString(): void {
        $container = new MessageBag();
        $container->add('foo.bar', 'baz');
        self::assertSame('{"foo.bar":["baz"]}', $container->__toString());
    }

    public function testGetFormat(): void {
        $container = new MessageBag();
        $container->setFormat(':message');
        self::assertSame(':message', $container->getFormat());
    }

    public function testConstructorUniquenessConsistency(): void {
        $messageBag = new MessageBag(
            dict['messages' => vec['first', 'second', 'third', 'third']],
        );
        $messages = $messageBag->getMessages();
        self::assertEquals(
            vec['first', 'second', 'third'],
            ($messages['messages'] ?? null),
        );

        $messageBag = new MessageBag();
        $messageBag->add('messages', 'first');
        $messageBag->add('messages', 'second');
        $messageBag->add('messages', 'third');
        $messageBag->add('messages', 'third');
        $messages = $messageBag->getMessages();
        self::assertEquals(
            vec['first', 'second', 'third'],
            ($messages['messages'] ?? null),
        );
    }
}

<<__EntryPoint>>
async function laravel_support_message_bag_test(): Awaitable<void> {
    await (new SupportMessageBagTest())->run();
}
