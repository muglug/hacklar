namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Console\CommandInput;

/**
 * Laravel's make:component. render() returns the view name, and the view
 * is written as an XHP class through make:view. An --inline component
 * returns an HtmlString, since there is no Blade to render an inline
 * template. --view writes only the view, as Laravel's anonymous
 * components do.
 */
final class ComponentMakeCommand extends \Illuminate\Console\GeneratorCommand {
    use \Illuminate\Console\Concerns\CreatesMatchingTest;

    protected string $type = 'Component';

    public function getName(): string {
        return 'make:component';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return $this->addTestOptions(vec[
            new InputOption(
                'inline',
                null,
                InputOption::VALUE_NONE,
                'Create a component that renders an inline view',
            ),
            new InputOption(
                'view',
                null,
                InputOption::VALUE_NONE,
                'Create an anonymous component with only a view',
            ),
            new InputOption(
                'path',
                null,
                InputOption::VALUE_REQUIRED,
                'The location where the component view should be created',
            ),
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the component already exists',
            ),
        ]);
    }

    // Execute the console command.
    <<__Override>>
    public async function handle(CommandInput $input): Awaitable<bool> {
        if ($input->flag('view')) {
            $this->setInput($input);
            await $this->interact($input);
            await $this->writeView();
            return true;
        }

        $created = await parent::handle($input);
        if (!$created && $this->option('force') is null) {
            return false;
        }

        if ($this->option('inline') is null) {
            await $this->writeView();
        }
        return $created;
    }

    <<__Override>>
    protected async function afterClassCreated(string $path): Awaitable<void> {
        await $this->handleTestCreation($path);
    }

    // Write the view for the component.
    protected async function writeView(): Awaitable<void> {
        $arguments = vec[$this->getView()];
        if ($this->option('force') is nonnull) $arguments[] = '--force';
        await $this->call('make:view', $arguments);
    }

    // Build the class with the given name.
    <<__Override>>
    protected function buildClass(string $name): string {
        return Str\replace(
            parent::buildClass($name),
            '{{ view }}',
            $this->getView(),
        );
    }

    // Get the view name relative to the view path.
    protected function getView(): string {
        $segments =
            Str\split(Str\replace($this->getNameInput(), '\\', '/'), '/');
        $name = $segments[C\count($segments) - 1];
        $segments = Vec\take($segments, C\count($segments) - 1);
        $option = $this->option('path');
        $path = $option is nonnull
            ? Str\split(Str\trim($option, '/'), '/')
            : Vec\concat(vec['components'], $segments);
        $path[] = $name;

        return Str\join(
            Vec\map(
                $path,
                $segment ==> \Illuminate\Support\Str::kebab($segment),
            ),
            '.',
        );
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->option('inline') is nonnull
            ? $this->resolveStubPath('/stubs/view-component.inline.stub')
            : $this->resolveStubPath('/stubs/view-component.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\View\\Components';
    }
}
