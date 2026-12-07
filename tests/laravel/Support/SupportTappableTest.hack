namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Support\Traits\Tappable;

/**
 * Port of laravel/framework tests/Support/SupportTappableTest.php.
 *
 * Left out: testTappableClassWithInvokableClass and
 * testTappableClassWithNoneInvokableClass — Hack has no __invoke objects;
 * the type checker rejects anything but a function.
 * Left out: testTappableClassWithoutCallback — the HigherOrderTapProxy
 * relies on __call.
 */
final class SupportTappableTest extends TestCase {
    <<__Override>>
    public function tests(): TestCaseList {
        return vec[
            tuple(
                'testTappableClassWithCallback',
                async () ==> $this->testTappableClassWithCallback(),
            ),
        ];
    }

    public function testTappableClassWithCallback(): void {
        $name = TappableClass::make()
            ->tap($tappable ==> $tappable->setName('MyName'))
            ->getName();

        self::assertSame('MyName', $name);
    }
}

final class TappableClass {
    use Tappable;

    private ?string $name;

    public static function make(): TappableClass {
        return new TappableClass();
    }

    public function setName(string $name): void {
        $this->name = $name;
    }

    public function getName(): ?string {
        return $this->name;
    }
}

<<__EntryPoint>>
async function laravel_support_tappable_test(): Awaitable<void> {
    await (new SupportTappableTest())->run();
}
