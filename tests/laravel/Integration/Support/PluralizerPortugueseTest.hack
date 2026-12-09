namespace Hacklar\Test\Laravel\Integration\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\{Collection, PluralCount, Pluralizer, Str};

/**
 * Port of laravel/framework tests/Integration/Support/PluralizerPortugueseTest.php.
 *
 * collect() is a Collection. Nothing is left out.
 */
final class PluralizerPortugueseTest extends TestCase {
    <<__Override>>
    protected function setUp(): void {
        Pluralizer::useLanguage('portuguese');
    }

    <<__Override>>
    protected function tearDown(): void {
        Pluralizer::useLanguage('english');
    }

    public function testBasicSingular(): void {
        self::assertSame('herói', Str::singular('heróis'));
        self::assertSame('irmão', Str::singular('irmãos'));
        self::assertSame('chafariz', Str::singular('chafarizes'));
        self::assertSame('colher', Str::singular('colheres'));
        self::assertSame('modelo', Str::singular('modelos'));
        self::assertSame('venda', Str::singular('vendas'));
        self::assertSame('usuário', Str::singular('usuários'));
        self::assertSame('comissão', Str::singular('comissões'));
    }

    public function testIrregulars(): void {
        self::assertSame('males', Str::plural('mal'));
        self::assertSame('lápis', Str::singular('lápis'));
    }

    public function testBasicPlural(): void {
        self::assertSame('fênix', Str::plural('fênix'));
        self::assertSame('palavras', Str::plural('palavra'));
        self::assertSame('modelos', Str::plural('modelo'));
        self::assertSame('vendas', Str::plural('venda'));
        self::assertSame('usuários', Str::plural('usuário'));
        self::assertSame('comissões', Str::plural('comissão'));
    }

    public function testCaseSensitiveSingularUsage(): void {
        self::assertSame('Criança', Str::singular('Crianças'));
        self::assertSame('CIDADÃO', Str::singular('CIDADÃOS'));
    }

    public function testCaseSensitiveSingularPlural(): void {
        self::assertSame('Crianças', Str::plural('Criança'));
        self::assertSame('CIDADÃOS', Str::plural('CIDADÃO'));
        self::assertSame('Testes', Str::plural('Teste'));
    }

    public function testPluralAppliedForStringEndingWithNumericCharacter(
    ): void {
        self::assertSame('Usuário1s', Str::plural('Usuário1'));
        self::assertSame('Usuário2s', Str::plural('Usuário2'));
        self::assertSame('Usuário3s', Str::plural('Usuário3'));
    }

    public function testPluralSupportsArrays(): void {
        self::assertSame('usuários', Str::plural('usuário', vec[]));
        self::assertSame('usuário', Str::plural('usuário', vec['um']));
        self::assertSame(
            'usuários',
            Str::plural('usuário', vec['um', 'dois']),
        );
    }

    public function testPluralSupportsCollections(): void {
        self::assertSame(
            'usuários',
            Str::plural('usuário', new Collection()),
        );
        self::assertSame(
            'usuário',
            Str::plural('usuário', new Collection(vec['um'])),
        );
        self::assertSame(
            'usuários',
            Str::plural('usuário', new Collection(vec['um', 'dois'])),
        );
    }

    public function testPluralStudlySupportsArrays(): void {
        $this->assertPluralStudly('AlgumUsuários', 'AlgumUsuário', vec[]);
        $this->assertPluralStudly('AlgumUsuário', 'AlgumUsuário', vec['um']);
        $this->assertPluralStudly(
            'AlgumUsuários',
            'AlgumUsuário',
            vec['um', 'dois'],
        );
    }

    public function testPluralStudlySupportsCollections(): void {
        $this->assertPluralStudly(
            'AlgumUsuários',
            'AlgumUsuário',
            new Collection(),
        );
        $this->assertPluralStudly(
            'AlgumUsuário',
            'AlgumUsuário',
            new Collection(vec['um']),
        );
        $this->assertPluralStudly(
            'AlgumUsuários',
            'AlgumUsuário',
            new Collection(vec['um', 'dois']),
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
async function laravel_integration_support_pluralizer_portuguese_test(
): Awaitable<void> {
    await (new PluralizerPortugueseTest())->run();
}
