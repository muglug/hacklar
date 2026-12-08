namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\{Str, Vec};
use type Illuminate\Support\Str as Strings;

/**
 * Laravel's make:mail. The content renders the named view through the
 * view factory. --view writes that view as an XHP class through
 * make:view; Markdown mail needs Blade components, so --markdown is left
 * out, as is Laravel's prompt for the kind of view.
 */
final class MailMakeCommand extends \Illuminate\Console\GeneratorCommand {
    use \Illuminate\Console\Concerns\CreatesMatchingTest;

    protected string $type = 'Mailable';

    public function getName(): string {
        return 'make:mail';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return $this->addTestOptions(vec[
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the mailable already exists',
            ),
            new InputOption(
                'view',
                null,
                InputOption::VALUE_REQUIRED,
                'Create a new Blade template for the mailable',
            ),
        ]);
    }

    // Execute the console command.
    <<__Override>>
    public async function handle(
        \Illuminate\Console\CommandInput $input,
    ): Awaitable<bool> {
        $created = await parent::handle($input);
        if (!$created && $this->option('force') is null) {
            return false;
        }

        if ($this->option('view') is nonnull) {
            await $this->writeView();
        }
        return $created;
    }

    <<__Override>>
    protected async function afterClassCreated(string $path): Awaitable<void> {
        await $this->handleTestCreation($path);
    }

    // Write the view for the mailable.
    protected async function writeView(): Awaitable<void> {
        await $this->call('make:view', vec[$this->getView()]);
    }

    // Build the class with the given name.
    <<__Override>>
    protected function buildClass(string $name): string {
        $class = Str\replace(
            parent::buildClass($name),
            '{{ subject }}',
            Strings::headline(
                Str\replace($name, $this->getNamespace($name).'\\', ''),
            ),
        );

        return Str\replace(
            $class,
            '{{ view }}',
            $this->option('view') is nonnull ? $this->getView() : 'view.name',
        );
    }

    // Get the view name.
    protected function getView(): string {
        $view = $this->option('view');

        if ($view is null || $view === '') {
            $name = Str\replace($this->getNameInput(), '\\', '/');
            $view = 'mail.'.
                Str\join(
                    Vec\map(
                        Str\split($name, '/'),
                        $part ==> Strings::kebab($part),
                    ),
                    '.',
                );
        }

        return $view;
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/mail.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Mail';
    }
}
