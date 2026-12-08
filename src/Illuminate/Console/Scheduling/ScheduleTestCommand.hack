namespace Illuminate\Console\Scheduling;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\CommandInput;
use type Illuminate\Container\Container;
use type Hacklar\OptionType;

/**
 * Laravel's schedule:test command: runs one scheduled event now, in the
 * foreground. Without --name it asks which, through the console's choice
 * prompt (Laravel uses Prompts' select).
 */
final class ScheduleTestCommand extends \Illuminate\Console\Command {
    public function __construct(
        protected Schedule $schedule,
        protected Container $container,
    ) {}

    public function register(Artisan $artisan): void {
        $artisan->options(
            'schedule:test [--name=NAME]',
            0,
            0,
            dict['name' => OptionType::VALUE],
            $input ==> $this->handle($input),
        );
    }

    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $phpBinary = Artisan::phpBinary();
        $commands = $this->schedule->events();
        $commandNames = Vec\map(
            $commands,
            $command ==> $command->command ?? $command->getSummaryForDisplay(),
        );
        if (C\is_empty($commandNames)) {
            await $this->info(
                '   INFO  No scheduled commands have been defined.',
            );
            return;
        }
        $name = $input->option('name');
        if ($name is nonnull && $name !== '') {
            $commandBinary = $phpBinary.' '.Artisan::artisanBinary();
            $matches = Vec\filter_with_key(
                $commandNames,
                ($_index, $commandName) ==>
                    Str\trim(Str\replace($commandName, $commandBinary, '')) ===
                        $name,
            );
            if (C\count($matches) !== 1) {
                await $this->info(
                    '   INFO  No matching scheduled command found.',
                );
                return;
            }
            $index = C\find_key(
                $commandNames,
                $commandName ==>
                    Str\trim(Str\replace($commandName, $commandBinary, '')) ===
                        $name,
            );
        } else {
            $index = await $this->getSelectedCommandByIndex($commandNames);
        }
        $event = $commands[$index as nonnull];
        $summary = $event->getSummaryForDisplay();
        $command = $event is CallbackEvent
            ? $summary
            : Str\trim(Str\replace($event->command ?? '', $phpBinary, ''));
        $description = Str\format(
            'Running [%s]%s',
            $command,
            $event->runInBackground ? ' normally in background' : '',
        );
        $event->runInBackground = false;
        try {
            await $event->run($this->container);
        } catch (\Throwable $e) {
            await $this->line('  '.$description.' FAIL');
            throw $e;
        }
        await $this->line('  '.$description.' DONE');
        if (!($event is CallbackEvent))
            await $this->line('  ⇂ '.$event->getSummaryForDisplay());
        await $this->newLine();
    }

    protected async function getSelectedCommandByIndex(
        vec<string> $commandNames,
    ): Awaitable<int> {
        if (C\count($commandNames) !== C\count(keyset($commandNames))) {
            // Some commands (likely closures) have the same name, append
            // unique indexes to each one.
            $uniqueCommandNames = Vec\map_with_key(
                $commandNames,
                ($index, $value) ==> $value.' ['.(string)$index.']',
            );
            $selected = await $this->choice(
                'Which command would you like to run?',
                $uniqueCommandNames,
            );
            return C\find_key(
                $uniqueCommandNames,
                $name ==> $name === $selected,
            ) as nonnull;
        }
        $selected = await $this->choice(
            'Which command would you like to run?',
            $commandNames,
        );
        return C\find_key($commandNames, $name ==> $name === $selected)
            as nonnull;
    }
}
