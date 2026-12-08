namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\{Str, Vec};
use type Illuminate\Console\CommandInput;
use type Illuminate\Support\Str as Strings;

/**
 * Laravel's make:notification. There is no Markdown mail here:
 * MailMessage::markdown() names a view in the view factory, so --markdown
 * writes that view as an XHP class through make:view (Laravel writes a
 * Blade <x-mail::message> template). Options take a value or none, so
 * --markdown= (an empty value) stands in for Laravel's --markdown without
 * one and names the view after the class.
 */
final class NotificationMakeCommand
    extends \Illuminate\Console\GeneratorCommand {
    use \Illuminate\Console\Concerns\CreatesMatchingTest;

    protected string $type = 'Notification';

    protected string $description = 'Create a new notification class';

    public function getName(): string {
        return 'make:notification';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return $this->addTestOptions(vec[
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the notification already exists',
            ),
            new InputOption(
                'markdown',
                'm',
                InputOption::VALUE_REQUIRED,
                'Create a new Markdown template for the notification',
            ),
        ]);
    }

    // Execute the console command.
    <<__Override>>
    public async function handle(CommandInput $input): Awaitable<bool> {
        $created = await parent::handle($input);
        if (!$created && $this->option('force') is null) {
            return false;
        }

        if ($this->option('markdown') is nonnull) {
            await $this->writeMarkdownTemplate();
        }
        return $created;
    }

    <<__Override>>
    protected async function afterClassCreated(string $path): Awaitable<void> {
        await $this->handleTestCreation($path);
    }

    // Write the Markdown template for the mailable: an XHP view.
    protected async function writeMarkdownTemplate(): Awaitable<void> {
        await $this->call('make:view', vec[$this->getView()]);
    }

    // Build the class with the given name.
    <<__Override>>
    protected function buildClass(string $name): string {
        $class = parent::buildClass($name);

        if ($this->option('markdown') is nonnull) {
            $class = Str\replace(
                Str\replace($class, 'DummyView', $this->getView()),
                '{{ view }}',
                $this->getView(),
            );
        }

        return $class;
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->option('markdown') is nonnull
            ? $this->resolveStubPath('/stubs/markdown-notification.stub')
            : $this->resolveStubPath('/stubs/notification.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Notifications';
    }

    // Perform actions after the user was prompted for missing arguments.
    <<__Override>>
    protected async function afterPromptingForMissingArguments(
        CommandInput $input,
    ): Awaitable<void> {
        if ($this->didReceiveOptions($input)) {
            return;
        }

        $wantsMarkdownView =
            await $this->confirm('Would you like to create a markdown view?');

        if ($wantsMarkdownView) {
            $markdownView = await $this->ask(
                'What should the markdown view be named?',
                $this->getView(),
            );

            $input->setOption('markdown', $markdownView);
        }
    }

    // Get the view name.
    protected function getView(): string {
        $view = $this->option('markdown');
        if ($view is nonnull && $view !== '') {
            return $view;
        }

        return 'mail.'.
            Str\join(
                Vec\map(
                    Str\split(
                        Str\replace($this->getNameInput(), '\\', '/'),
                        '/',
                    ),
                    $path ==> Strings::kebab($path),
                ),
                '.',
            );
    }
}
