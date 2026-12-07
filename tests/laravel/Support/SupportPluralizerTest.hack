namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\{Collection, Pluralizer, PluralCount, Str};

/**
 * Port of laravel/framework tests/Support/SupportPluralizerTest.php.
 *
 * Nothing is left out. collect() is a Collection. The port adds
 * testUseLanguage, as only the English inflector is ported.
 */
final class SupportPluralizerTest extends TestCase {
    public function testBasicSingular(): void {
        self::assertSame('child', Str::singular('children'));
    }

    public function testBasicPlural(): void {
        self::assertSame('children', Str::plural('child'));
        self::assertSame('cod', Str::plural('cod'));
        self::assertSame('The words', Str::plural('The word'));
        self::assertSame('Bouquetés', Str::plural('Bouqueté'));
    }

    public function testCaseSensitiveSingularUsage(): void {
        self::assertSame('Child', Str::singular('Children'));
        self::assertSame('CHILD', Str::singular('CHILDREN'));
        self::assertSame('Test', Str::singular('Tests'));
    }

    public function testCaseSensitiveSingularPlural(): void {
        self::assertSame('Children', Str::plural('Child'));
        self::assertSame('CHILDREN', Str::plural('CHILD'));
        self::assertSame('Tests', Str::plural('Test'));
        self::assertSame('children', Str::plural('cHiLd'));
    }

    public function testIfEndOfWordPlural(): void {
        self::assertSame('VortexFields', Str::plural('VortexField'));
        self::assertSame('MatrixFields', Str::plural('MatrixField'));
        self::assertSame('IndexFields', Str::plural('IndexField'));
        self::assertSame('VertexFields', Str::plural('VertexField'));

        // This is expected behavior, use "Str::pluralStudly" instead.
        self::assertSame('RealHumen', Str::plural('RealHuman'));
    }

    public function testPluralWithNegativeCount(): void {
        self::assertSame('test', Str::plural('test', 1));
        self::assertSame('tests', Str::plural('test', 2));
        self::assertSame('test', Str::plural('test', -1));
        self::assertSame('tests', Str::plural('test', -2));
    }

    public function testPluralStudly(): void {
        $this->assertPluralStudly('RealHumans', 'RealHuman');
        $this->assertPluralStudly('Models', 'Model');
        $this->assertPluralStudly('VortexFields', 'VortexField');
        $this->assertPluralStudly(
            'MultipleWordsInOneStrings',
            'MultipleWordsInOneString',
        );
    }

    public function testPluralStudlyWithCount(): void {
        $this->assertPluralStudly('RealHuman', 'RealHuman', 1);
        $this->assertPluralStudly('RealHumans', 'RealHuman', 2);
        $this->assertPluralStudly('RealHuman', 'RealHuman', -1);
        $this->assertPluralStudly('RealHumans', 'RealHuman', -2);
    }

    public function testPluralNotAppliedForStringEndingWithNonAlphanumericCharacter(
    ): void {
        self::assertSame('Alien.', Str::plural('Alien.'));
        self::assertSame('Alien!', Str::plural('Alien!'));
        self::assertSame('Alien ', Str::plural('Alien '));
        self::assertSame('50%', Str::plural('50%'));
    }

    public function testPluralAppliedForStringEndingWithNumericCharacter(
    ): void {
        self::assertSame('User1s', Str::plural('User1'));
        self::assertSame('User2s', Str::plural('User2'));
        self::assertSame('User3s', Str::plural('User3'));
    }

    public function testPluralSupportsArrays(): void {
        self::assertSame('users', Str::plural('user', vec[]));
        self::assertSame('user', Str::plural('user', vec['one']));
        self::assertSame('users', Str::plural('user', vec['one', 'two']));
    }

    public function testPluralSupportsCollections(): void {
        self::assertSame('users', Str::plural('user', new Collection()));
        self::assertSame(
            'user',
            Str::plural('user', new Collection(vec['one'])),
        );
        self::assertSame(
            'users',
            Str::plural('user', new Collection(vec['one', 'two'])),
        );
    }

    public function testPluralStudlySupportsArrays(): void {
        $this->assertPluralStudly('SomeUsers', 'SomeUser', vec[]);
        $this->assertPluralStudly('SomeUser', 'SomeUser', vec['one']);
        $this->assertPluralStudly('SomeUsers', 'SomeUser', vec['one', 'two']);
    }

    public function testPluralStudlySupportsCollections(): void {
        $this->assertPluralStudly('SomeUsers', 'SomeUser', new Collection());
        $this->assertPluralStudly(
            'SomeUser',
            'SomeUser',
            new Collection(vec['one']),
        );
        $this->assertPluralStudly(
            'SomeUsers',
            'SomeUser',
            new Collection(vec['one', 'two']),
        );
    }

    public function testUseLanguage(): void {
        $inflector = Pluralizer::inflector();
        Pluralizer::useLanguage('english');
        self::assertNotSame($inflector, Pluralizer::inflector());
        self::assertSame('children', Str::plural('child'));

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> Pluralizer::useLanguage('french'),
        );
    }

    private function assertPluralStudly(
        string $expected,
        string $value,
        PluralCount $count = 2,
    ): void {
        self::assertSame($expected, Str::pluralStudly($value, $count));
    }
}

<<__EntryPoint>>
async function laravel_support_pluralizer_test(): Awaitable<void> {
    await (new SupportPluralizerTest())->run();
}
