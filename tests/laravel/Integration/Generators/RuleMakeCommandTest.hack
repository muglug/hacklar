namespace Hacklar\Test\Laravel\Integration\Generators;

/**
 * Port of laravel/framework tests/Integration/Generators/RuleMakeCommandTest.php.
 *
 * validate() takes a ValidationFailCallback in place of a Closure. An
 * implicit rule implements HackCompat\Validation\HasImplicitFlag, whose
 * implicit() method stands in for the public $implicit property.
 */
final class RuleMakeCommandTest extends TestCase {
    public async function testItCanGenerateRuleFile(): Awaitable<void> {
        self::assertSame(0, await $this->artisan('make:rule', vec['Foo']));

        $this->assertFileContains(
            vec[
                'namespace App\Rules;',
                'ValidationRule',
                'final class Foo implements ValidationRule',
            ],
            'app/Rules/Foo.hack',
        );
    }

    public async function testItCanGenerateInvokableRuleFile(
    ): Awaitable<void> {
        self::assertSame(0, await $this->artisan('make:rule', vec['Foo']));

        $this->assertFileContains(
            vec[
                'namespace App\Rules;',
                'final class Foo implements ValidationRule',
                'public function validate(',
                'ValidationFailCallback $fail,',
            ],
            'app/Rules/Foo.hack',
        );
    }

    public async function testItCanGenerateImplicitRuleFile(): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:rule', vec['Foo', '--implicit']),
        );

        $this->assertFileContains(
            vec[
                'namespace App\Rules;',
                'final class Foo implements ValidationRule, HasImplicitFlag',
                'public function implicit(): bool',
                'public function validate(',
            ],
            'app/Rules/Foo.hack',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_rule_make_command_test(
): Awaitable<void> {
    await (new RuleMakeCommandTest())->run();
}
