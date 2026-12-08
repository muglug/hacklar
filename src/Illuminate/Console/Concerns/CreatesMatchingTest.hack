namespace Illuminate\Console\Concerns;

use namespace HH\Lib\{Dict, Str};
use type Hacklar\OptionType;

/**
 * Laravel's --test option for generators: after the class is written,
 * make:test writes a matching feature test. Laravel's --pest and
 * --phpunit options are left out, as Hack tests have one style. The
 * generator calls handleTestCreation() from afterClassCreated(), where
 * Laravel's GeneratorCommand checks class_uses_recursive() for the trait.
 */
trait CreatesMatchingTest {
    require extends \Illuminate\Console\GeneratorCommand;

    // The options with --test added.
    protected function addTestOptions(
        dict<string, OptionType> $options,
    ): dict<string, OptionType> {
        return Dict\merge($options, dict['test' => OptionType::FLAG]);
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
