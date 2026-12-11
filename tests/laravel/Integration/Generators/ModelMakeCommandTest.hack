namespace Hacklar\Test\Laravel\Integration\Generators;

use namespace HH\Lib\C;
use type Illuminate\Container\Container;
use type Illuminate\Process\Factory as Process;

/**
 * Port of laravel/framework tests/Integration/Generators/ModelMakeCommandTest.php.
 *
 * Models are generated from SQL schema snapshots: make:model writes
 * database/schema/<table>.sql and a JSON sidecar naming the class, then
 * runs bin/models for the table. The process factory is faked, so the
 * tests check the snapshot and the bin/models invocation in place of the
 * model class.
 * Left out: the --pivot, --morph-pivot, --controller, --factory, --seed,
 * --migration and --all cases, as those options are not ported (the
 * snapshot stands in for the migration), and the prompt for additional
 * components of an existing model.
 *
 * Left out by name:
 * - The --pivot, --morph-pivot, --controller, --factory, --seed, --migration
 *   and --all options are not ported:
 *   testItCanGenerateModelFileWithPivotOption,
 *   testItCanGenerateModelFileWithMorphPivotOption,
 *   testItCanGenerateModelFileWithControllerOption,
 *   testItCanGenerateModelFileWithFactoryOption,
 *   testItCanGenerateModelFileWithFactoryOptionForDeepFolder,
 *   testItGeneratesModelWithHasFactoryTraitWhenUsingAllOption,
 *   testItCanGenerateModelFileWithMigrationOption,
 *   testItPreservesMigrationGenerationOrderForModelsCreatedWithinTheSameSecond,
 *   testItCanGenerateModelFileWithSeederption,
 *   testItCanGenerateNestedModelFileWithControllerOption.
 * - The prompt for additional components of an existing model:
 *   testItAsksForAdditionalComponentsForExistingModel.
 */
final class ModelMakeCommandTest extends TestCase {
    private Process $process;

    public function __construct() {
        parent::__construct();
        $this->process = new Process();
    }

    <<__Override>>
    protected function registerServices(Container $services): void {
        $this->process = (new Process())->fake();
        $services->instance<Process>($this->process);
    }

    public async function testItCanGenerateModelFile(): Awaitable<void> {
        self::assertSame(0, await $this->artisan('make:model', vec['Foo']));

        $this->assertFileContains(
            vec[
                'CREATE TABLE foos (',
                'id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY',
            ],
            'database/schema/foos.sql',
        );
        $this->assertFileContains(
            vec['"class_name": "Foo"'],
            'database/schema/foos.json',
        );
        $base = $this->app()->basePath();
        $this->process->assertRan(
            ($process, $_result) ==> {
                $command = $process->command;
                return $command is vec<_> &&
                    C\contains($command, 'foos') &&
                    C\contains($command, $base.'/database/schema') &&
                    C\contains($command, $base.'/generated');
            },
        );
        $this->assertFilenameNotExists('app/Policies/FooPolicy.hack');
        $this->assertFilenameNotExists('tests/Feature/Models/FooTest.hack');
    }

    public async function testItCanGenerateNestedModelFile(): Awaitable<void> {
        self::assertSame(0, await $this->artisan('make:model', vec['Foo/Bar']));

        $this->assertFileContains(
            vec['CREATE TABLE bars ('],
            'database/schema/bars.sql',
        );
        $this->assertFileContains(
            vec['"class_name": "Bar"'],
            'database/schema/bars.json',
        );
    }

    public async function testItCanGenerateModelFileWithPolicyOption(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:model', vec['Foo', '--policy']),
        );

        $this->assertFilenameExists('database/schema/foos.sql');
        $this->assertFileContains(
            vec[
                'namespace App\Policies;',
                'use type App\Models\Foo;',
                'final class FooPolicy implements Policy<Foo>',
            ],
            'app/Policies/FooPolicy.hack',
        );
    }

    public async function testItCanGenerateModelFileWithTest(
    ): Awaitable<void> {
        self::assertSame(
            0,
            await $this->artisan('make:model', vec['Foo', '--test']),
        );

        $this->assertFilenameExists('database/schema/foos.sql');
        $this->assertFilenameExists('tests/Feature/Models/FooTest.hack');
    }

    public async function testItFailsWhenModelGenerationFails(
    ): Awaitable<void> {
        $this->process->fake(
            $_ ==> new \Illuminate\Process\FakeProcessResult(
                '',
                1,
                '',
                'bad schema',
            ),
        );

        self::assertSame(1, await $this->artisan('make:model', vec['Foo']));
    }
}

<<__EntryPoint>>
async function laravel_integration_generators_model_make_command_test(
): Awaitable<void> {
    await (new ModelMakeCommandTest())->run();
}
