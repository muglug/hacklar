namespace Illuminate\Foundation\Console;

use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Foundation\Application;

// Laravel's env: displays the current framework environment.
final class EnvironmentCommand extends \Illuminate\Console\Command {
    public function __construct(private Application $laravel) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'env',
            0,
            0,
            dict[],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        await $this->components->info(\HH\Lib\Str\format(
            'The application environment is [%s].',
            $this->laravel->environment(),
        ));
    }
}
