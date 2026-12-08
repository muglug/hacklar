namespace Illuminate\Foundation\Console;

use namespace HH\Lib\Str;
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Contracts\Config\Repository;
use type Illuminate\Foundation\Application;
use type Illuminate\Support\Arr;

/**
 * Laravel's config:show. Configuration is typed per service here, so the
 * command shows the bound configuration repository
 * (Illuminate\Contracts\Config\Repository) and fails when none is bound.
 */
final class ConfigShowCommand extends \Illuminate\Console\Command {
    public function __construct(private Application $laravel) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'config:show CONFIG',
            1,
            1,
            dict[],
            $input ==> $this->handle($input),
        );
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $config = $input->arguments[0];

        $repository = $this->laravel->bound<Repository>()
            ? $this->laravel->make<Repository>()
            : null;
        if ($repository is null || !$repository->has($config)) {
            $this->fail(
                'Configuration file or key <comment>'.
                $config.
                '</comment> does not exist.',
            );
        }

        await $this->newLine();
        await $this->render($repository, $config);
        await $this->newLine();
    }

    // Render the configuration values.
    public async function render(
        Repository $repository,
        string $name,
    ): Awaitable<void> {
        $data = $repository->get($name);

        if (!($data is KeyedContainer<_, _>)) {
            await $this->title($name, $this->formatValue($data));
            return;
        }

        await $this->title($name);

        foreach (Arr::dot($data) as $key => $value) {
            await $this->components->twoColumnDetail(
                $this->formatKey((string)$key),
                $this->formatValue($value),
            );
        }
    }

    // Render the title.
    public function title(
        string $title,
        ?string $subtitle = null,
    ): Awaitable<void> {
        return $this->components->twoColumnDetail(
            '<fg=green;options=bold>'.$title.'</>',
            $subtitle,
        );
    }

    // Format the given configuration key.
    protected function formatKey(string $key): string {
        $last = Str\search_last($key, '.');
        if ($last is null) return $key;
        return Str\format(
            '<fg=gray>%s ⇁</> %s',
            Str\replace(Str\slice($key, 0, $last), '.', ' ⇁ '),
            Str\slice($key, $last + 1),
        );
    }

    // Format the given configuration value.
    protected function formatValue(mixed $value): string {
        if ($value is bool)
            return Str\format(
                '<fg=#ef8414;options=bold>%s</>',
                $value ? 'true' : 'false',
            );
        if ($value is null) return '<fg=#ef8414;options=bold>null</>';
        if ($value is num || ($value is string && \is_numeric($value)))
            return '<fg=#ef8414;options=bold>'.(string)$value.'</>';
        if ($value is Container<_>) return '[]';
        if ($value is string) return $value;
        if (\is_object($value)) return \get_class($value);
        return (string)\print_r($value, true);
    }
}
