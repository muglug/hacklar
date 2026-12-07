namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\{MessageBag, ViewErrorBag};

/**
 * Port of laravel/framework tests/Support/SupportViewErrorBagTest.php.
 * Left out, as ViewErrorBag's magic is not ported:
 * testDynamicCallToDefaultMessageBag (__call), testDynamicallyGetBag
 * (__get) and testDynamicallyPutBag (__set). The (string) cast is
 * __toString(), and MessageBag's list constructor arguments are dicts
 * with integer keys.
 */
final class SupportViewErrorBagTest extends TestCase {
    public function testHasBagTrue(): void {
        $viewErrorBag = new ViewErrorBag();
        $viewErrorBag->put(
            'default',
            new MessageBag(dict[0 => 'msg1', 1 => 'msg2']),
        );
        self::assertTrue($viewErrorBag->hasBag());
    }

    public function testHasBagFalse(): void {
        $viewErrorBag = new ViewErrorBag();
        self::assertFalse($viewErrorBag->hasBag());
    }

    public function testGet(): void {
        $messageBag = new MessageBag();
        $viewErrorBag = new ViewErrorBag();
        $viewErrorBag = $viewErrorBag->put('default', $messageBag);
        self::assertEquals($messageBag, $viewErrorBag->getBag('default'));
    }

    public function testGetBagWithNew(): void {
        $viewErrorBag = new ViewErrorBag();
        self::assertInstanceOf(
            MessageBag::class,
            $viewErrorBag->getBag('default'),
        );
    }

    public function testGetBags(): void {
        $messageBag1 = new MessageBag();
        $messageBag2 = new MessageBag();
        $viewErrorBag = new ViewErrorBag();
        $viewErrorBag->put('default', $messageBag1);
        $viewErrorBag->put('default2', $messageBag2);
        self::assertEquals(
            dict[
                'default' => $messageBag1,
                'default2' => $messageBag2,
            ],
            $viewErrorBag->getBags(),
        );
    }

    public function testPut(): void {
        $messageBag = new MessageBag();
        $viewErrorBag = new ViewErrorBag();
        $viewErrorBag = $viewErrorBag->put('default', $messageBag);
        self::assertEquals(
            dict['default' => $messageBag],
            $viewErrorBag->getBags(),
        );
    }

    public function testAnyTrue(): void {
        $viewErrorBag = new ViewErrorBag();
        $viewErrorBag->put('default', new MessageBag(dict[0 => 'message']));
        self::assertTrue($viewErrorBag->any());
    }

    public function testAnyFalse(): void {
        $viewErrorBag = new ViewErrorBag();
        $viewErrorBag->put('default', new MessageBag());
        self::assertFalse($viewErrorBag->any());
    }

    public function testAnyFalseWithEmptyErrorBag(): void {
        $viewErrorBag = new ViewErrorBag();
        self::assertFalse($viewErrorBag->any());
    }

    public function testCount(): void {
        $viewErrorBag = new ViewErrorBag();
        $viewErrorBag->put(
            'default',
            new MessageBag(dict[0 => 'message', 1 => 'second']),
        );
        self::assertCount(2, $viewErrorBag);
    }

    public function testCountWithNoMessagesInMessageBag(): void {
        $viewErrorBag = new ViewErrorBag();
        $viewErrorBag->put('default', new MessageBag());
        self::assertCount(0, $viewErrorBag);
    }

    public function testCountWithNoMessageBags(): void {
        $viewErrorBag = new ViewErrorBag();
        self::assertCount(0, $viewErrorBag);
    }

    public function testToString(): void {
        $viewErrorBag = new ViewErrorBag();
        $viewErrorBag = $viewErrorBag->put(
            'default',
            new MessageBag(dict['message' => 'content']),
        );
        self::assertSame(
            '{"message":["content"]}',
            $viewErrorBag->__toString(),
        );
    }
}

<<__EntryPoint>>
async function laravel_support_view_error_bag_test(): Awaitable<void> {
    await (new SupportViewErrorBagTest())->run();
}
