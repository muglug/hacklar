namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{C, Math, Str, Vec};
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Console\View\Components\Component;
use type Illuminate\Foundation\{DevCommand, DevCommands};
use type Hacklar\OptionType;

/**
 * Laravel's dev:list. Hack differences:
 * - The terminal width is COLUMNS, else 80, where Laravel asks Laravel
 *   Prompts' terminal.
 * - The failure status is raised as a Hacklar\CommandFailed without a
 *   message, as handlers return no status.
 */
final class DevListCommand extends \Illuminate\Console\Command {
    protected string $description = 'List the registered dev processes';

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'dev:list [--json] [--filter=FILTER] [--except-vendor] [--only-vendor]',
            0,
            0,
            dict[
                'json' => OptionType::FLAG,
                'filter' => OptionType::VALUE,
                'except-vendor' => OptionType::FLAG,
                'only-vendor' => OptionType::FLAG,
            ],
            $input ==> $this->handle($input),
        );
        $artisan->describe('dev:list', $this->description);
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $devCommands = Vec\map(
            $this->filterCommands(DevCommands::commands()),
            $command ==> dict[
                'command' => $command['command'],
                'name' => $command['name'],
                'color' => $command['color'],
                'source' => $this->formatSource($command['source']),
                'priority' => $command['priority'],
            ],
        );

        if (
            $this->option('json') is nonnull || !$this->getOutput()->interactive
        ) {
            await $this->getOutput()->writeln((string)\json_encode($devCommands));

            if (C\is_empty($devCommands) && $this->isFiltering()) {
                throw new \Hacklar\CommandFailed('', 1);
            }
            return;
        }

        await $this->newLine();

        if (C\is_empty($devCommands)) {
            if ($this->isFiltering()) {
                await $this->components->error(
                    "Your application doesn't have any dev processes matching the given criteria.",
                );

                throw new \Hacklar\CommandFailed('', 1);
            }

            await $this->components
                ->warn("Your application doesn't have any dev processes.");

            return;
        }

        $longestName = Math\max(Vec\map(
            $devCommands,
            $command ==> Str\length($command['name'] as string),
        )) ??
            0;

        $columns = self::terminalColumns();
        $output = $this->getOutput();

        foreach ($devCommands as $devCommand) {
            $label = Str\pad_right($devCommand['name'] as string, $longestName);
            $command = $devCommand['command'] as string;
            $source = ' '.($devCommand['source'] as string);
            $textWidth = self::width($label) +
                self::width($command) +
                self::width($source);
            $spaceBuffer = 6;

            $dots =
                Str\repeat('.', Math\maxva(0, $columns - $textWidth - $spaceBuffer));

            // Truncate source if it doesn't fit, but ensure command is
            // always fully visible.
            if ($textWidth + $spaceBuffer > $columns) {
                $availableSourceWidth = Math\maxva(
                    0,
                    $columns -
                        self::width($label) -
                        self::width($command) -
                        self::width($dots) -
                        $spaceBuffer,
                );

                $source = \Illuminate\Support\Str::limit(
                    $source,
                    $availableSourceWidth - 1,
                    '…',
                );
            }

            await $output->line(Component::formatFor(
                $output,
                Str\format(
                    '  <fg=%s>%s</> %s <fg=#6C7280>%s%s</>',
                    ($devCommand['color'] as ?string) ?? 'default',
                    $label,
                    $command,
                    $dots,
                    $source,
                ),
            ));
        }

        $countText = 'Showing ['.
            C\count($devCommands).
            '] dev '.
            (C\count($devCommands) === 1 ? 'command' : 'commands').
            ' ';

        $countSpaces = Math\maxva(0, $columns - self::width($countText) - 1);
        $spaces = Str\repeat(' ', $countSpaces);

        await $this->newLine();
        await $output->line(Component::formatFor(
            $output,
            $spaces.'<fg=blue;options=bold>'.$countText.'</>',
        ));
        await $this->newLine();
    }

    // Determine if the given command is a vendor command.
    protected function isVendorCommand(
        \Illuminate\Foundation\DevCommandArray $command,
    ): bool {
        return $command['priority'] === DevCommand::PRIORITY_VENDOR;
    }

    // Determine if any filter options are active.
    protected function isFiltering(): bool {
        return ($this->option('filter') ?? '') !== '' ||
            $this->option('except-vendor') is nonnull ||
            $this->option('only-vendor') is nonnull;
    }

    // Filter the given commands based on the given options.
    protected function filterCommands(
        vec<\Illuminate\Foundation\DevCommandArray> $commands,
    ): vec<\Illuminate\Foundation\DevCommandArray> {
        $filter = $this->option('filter') ?? '';
        if ($filter !== '') {
            $commands = Vec\filter(
                $commands,
                $command ==> Str\contains($command['name'], $filter) ||
                    Str\contains($command['command'], $filter),
            );
        }

        if ($this->option('except-vendor') is nonnull) {
            $commands = Vec\filter(
                $commands,
                $command ==> !$this->isVendorCommand($command),
            );
        }

        if ($this->option('only-vendor') is nonnull) {
            $commands = Vec\filter(
                $commands,
                $command ==> $this->isVendorCommand($command),
            );
        }

        return $commands;
    }

    // Format the source location for display.
    protected function formatSource(
        \Illuminate\Foundation\DevCommandSource $source,
    ): string {
        $file = $source['file'] ?? null;
        $line = $source['line'] ?? null;
        $class = $source['class'] ?? null;
        $function = $source['function'] ?? null;

        if ($class is string && $class !== '') {
            return $class.'@'.(string)($function as ?string);
        }

        return Str\join(
            Vec\filter(
                vec[
                    $file is string ? $file : '',
                    $line is int ? (string)$line : '',
                ],
                $part ==> $part !== '',
            ),
            ':',
        );
    }

    // Hack-only: the display width of a string.
    private static function width(string $text): int {
        return (int)\mb_strwidth($text);
    }

    // Hack-only: the terminal's columns, as Laravel Prompts reads them.
    private static function terminalColumns(): int {
        $columns = \getenv('COLUMNS');
        return $columns is string && (int)$columns > 0 ? (int)$columns : 80;
    }
}
