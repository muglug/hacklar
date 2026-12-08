namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\Str;

/**
 * Laravel's make:test. Tests are Hack classes with test_* methods under
 * tests/Feature or tests/Unit; Pest is not available, so --pest and
 * --phpunit are left out, as is Laravel's prompt for the kind of test.
 */
final class TestMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Test';

    public function getName(): string {
        return 'make:test';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the test even if the test already exists',
            ),
            new InputOption(
                'unit',
                'u',
                InputOption::VALUE_NONE,
                'Create a unit test',
            ),
        ];
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        $suffix = $this->option('unit') is nonnull ? '.unit.stub' : '.stub';
        return $this->resolveStubPath('/stubs/test'.$suffix);
    }

    // Get the destination class path.
    <<__Override>>
    protected function getPath(string $name): string {
        $name = Str\strip_prefix($name, $this->rootNamespace());

        return $this->laravel->basePath('tests').
            Str\replace($name, '\\', '/').
            '.hack';
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $this->option('unit') is nonnull
            ? $rootNamespace.'\\Unit'
            : $rootNamespace.'\\Feature';
    }

    // Get the root namespace for the class.
    <<__Override>>
    protected function rootNamespace(): string {
        return 'Tests';
    }
}
