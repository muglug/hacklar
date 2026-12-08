namespace Hacklar\Test\Laravel\Translation;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Translation\MessageSelector;

/**
 * Port of laravel/framework tests/Translation/TranslationMessageSelectorTest.php.
 * Every test and data set is ported; the provider is an instance method.
 */
final class TranslationMessageSelectorTest extends TestCase {
    <<DataProvider('chooseTestData')>>
    public function testChoose(
        string $expected,
        string $id,
        \HackCompat\Scalar $number,
    ): void {
        $selector = new MessageSelector();

        self::assertEquals($expected, $selector->choose($id, $number, 'en'));
    }

    public function testChooseWithFloatDoesNotTriggerDeprecation(): void {
        $selector = new MessageSelector();

        self::assertSame(
            'many',
            $selector->choose('{0} zero|{1} one|[2,*] many', 2.75, 'pl'),
        );
    }

    public function testChoosePluralizesFloats(): void {
        $selector = new MessageSelector();

        self::assertSame(
            'plural',
            $selector->choose('singular|plural', 0.5, 'en'),
        );
    }

    public function testChooseUsesAbsoluteValueForPluralRules(): void {
        $selector = new MessageSelector();

        self::assertSame('item', $selector->choose('item|items', -1, 'en'));
        self::assertSame('items', $selector->choose('item|items', -2, 'en'));

        self::assertSame(
            'файл',
            $selector->choose('файл|файла|файлов', -1, 'ru'),
        );
        self::assertSame(
            'файла',
            $selector->choose('файл|файла|файлов', -2, 'ru'),
        );
        self::assertSame(
            'файлов',
            $selector->choose('файл|файла|файлов', -5, 'ru'),
        );
        self::assertSame(
            'файл',
            $selector->choose('файл|файла|файлов', -21, 'ru'),
        );

        self::assertSame(
            'minus one',
            $selector->choose('{-1} minus one|[*,*] other', -1, 'en'),
        );
        self::assertSame('items', $selector->choose('item|items', '-3', 'en'));
        self::assertSame('items', $selector->choose('item|items', null, 'en'));
    }

    public function chooseTestData(): vec<vec<mixed>> {
        return vec[
            vec['first', 'first', 1],
            vec['first', 'first', 10],
            vec['first', 'first|second', 1],
            vec['second', 'first|second', 10],
            vec['second', 'first|second', 0],

            vec['first', '{0}  first|{1}second', 0],
            vec['first', '{1}first|{2}second', 1],
            vec['second', '{1}first|{2}second', 2],
            vec['first', '{2}first|{1}second', 2],
            vec['second', '{9}first|{10}second', 0],
            vec['first', '{9}first|{10}second', 1],
            vec['', '{0}|{1}second', 0],
            vec['', '{0}first|{1}', 1],
            vec['second', '{1.3}first|{2.3}second', .3],
            vec['first', '{1.3}first|{2.3}second', 1.3],
            vec['second', '{1.3}first|{2.3}second', 2.3],
            vec[
                'first
            line',
                '{1}first
            line|{2}second',
                1,
            ],
            vec[
                "first \n
            line",
                "{1}first \n
            line|{2}second",
                1,
            ],

            vec['first', '{0}  first|[1,9]second', 0],
            vec['second', '{0}first|[1,9]second', 1],
            vec['second', '{0}first|[1,9]second', 10],
            vec['first', '{0}first|[2,9]second', 1],
            vec['second', '[4,*]first|[1,3]second', 1],
            vec['first', '[4,*]first|[1,3]second', 100],
            vec['second', '[1,5]first|[6,10]second', 7],
            vec['first', '[*,4]first|[5,*]second', 1],
            vec['second', '[5,*]first|[*,4]second', 1],
            vec['second', '[5,*]first|[*,4]second', 0],

            vec['first', '{0}first|[1,3]second|[4,*]third', 0],
            vec['second', '{0}first|[1,3]second|[4,*]third', 1],
            vec['third', '{0}first|[1,3]second|[4,*]third', 9],

            vec['first', '[*,-1]first|{0}second|[1,*]third', -4],
            vec['first', '[*,-1] first|{0} second|[1,*] third', -4],
            vec['second', '[*,-1]first|{0}second|[1,*]third', 0],
            vec['second', '[*,-1] first|{0} second|[1,*] third', 0],
            vec['third', '[*,-1]first|{0}second|[1,*]third', 9],
            vec['first', '[-5,-1]first|{0}second|[1,*]third', -4],

            vec['first', 'first|second|third', 1],
            vec['second', 'first|second|third', 9],
            vec['second', 'first|second|third', 0],

            vec['first', '{0}  first | { 1 } second', 0],
            vec['second', '{0}  first | { 1 } second', 1],
            vec['first', '[4,*]first | [1,3]second', 100],
            vec['second', '[4,*]first | [1,3]second', 1],

            vec[
                '[first](//example.com)',
                '[first](//example.com)|[second](//test.com)',
                1,
            ],
            vec[
                '[second](//test.com)',
                '[first](//example.com)|[second](//test.com)',
                2,
            ],
            vec[
                '[first](//example.com)',
                '{0}[first](//example.com)|{1}[second](//test.com)',
                0,
            ],
            vec[
                '[second](//test.com)',
                '{0}[first](//example.com)|{1}[second](//test.com)',
                1,
            ],
            vec[
                '[first](//example.com)',
                '{0}[first](//example.com)|[2,*][second](//test.com)',
                0,
            ],
            vec[
                '[first](//example.com)',
                '{0}[first](//example.com)|[2,*][second](//test.com)',
                1,
            ],
            vec[
                '[second](//test.com)',
                '{0}[first](//example.com)|[2,*][second](//test.com)',
                10,
            ],
            vec[
                '[first](//example.com)',
                '{0}[first](//example.com)|{2.3}[second](//test.com)',
                0,
            ],
            vec[
                '[first](//example.com)',
                '{0}[first](//example.com)|{2.3}[second](//test.com)',
                1,
            ],
            vec[
                '[second](//test.com)',
                '{0}[first](//example.com)|{2.3}[second](//test.com)',
                2.3,
            ],
        ];
    }
}

<<__EntryPoint>>
async function laravel_translation_message_selector_test(): Awaitable<void> {
    await (new TranslationMessageSelectorTest())->run();
}
