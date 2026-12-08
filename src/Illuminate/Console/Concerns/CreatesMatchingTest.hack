namespace Illuminate\Console\Concerns;

use namespace HH\Lib\Str;
use type HackCompat\Console\InputOption;

/**
 * Laravel's --test option for generators: after the class is written,
 * make:test writes a matching feature test. Laravel's --pest and
 * --phpunit options are left out, as Hack tests have one style. The
 * generator calls handleTestCreation() from afterClassCreated(), where
 * Laravel's GeneratorCommand checks class_uses_recursive() for the trait.
 */
trait CreatesMatchingTest {
    require extends \Illuminate\Console\GeneratorCommand;

    // The options with --test added. Laravel adds it to the command's
    // definition; the generator's getOptions() passes its options here
    // instead, as the definition is built from getOptions().
    protected function addTestOptions(
        vec<InputOption> $options,
    ): vec<InputOption> {
        $options[] = new InputOption(
            'test',
            null,
            InputOption::VALUE_NONE,
            'Generate an accompanying Test test for the '.$this->type,
        );
        return $options;
    }

    // Create the matching test case if requested.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected async function handleTestCreation(string $path): Awaitable<bool> {
        if ($this->option('test') is null) {
            return false;
        }

        $name = Str\strip_prefix($path, $this->laravel->path());
        $name = Str\strip_suffix($name, '.hack');
        $arguments =
            vec[Str\replace(Str\trim_left($name, '/').'Test', '\\', '/')];
        if ($this->option('force') is nonnull) $arguments[] = '--force';
        return (await $this->call('make:test', $arguments)) === 0;
    }
}
