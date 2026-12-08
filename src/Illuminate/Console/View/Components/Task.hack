namespace Illuminate\Console\View\Components;

use namespace HH\Lib\{Math, Str};
use type Illuminate\Console\View\TaskResult;

/**
 * Runs a task after writing its description, then fills the line with
 * gray dots, the run time and DONE, FAIL or SKIPPED. The task returns an
 * awaitable; as in Laravel, a result of TaskResult::Failure's or
 * TaskResult::Skipped's value marks the task, any other result is DONE,
 * and a thrown exception writes FAIL before it propagates.
 */
final class Task extends Component {
    use \Illuminate\Support\InteractsWithTime;

    public async function render(
        string $description,
        ?(function(): Awaitable<mixed>) $task = null,
        int $verbosity = 0,
    ): Awaitable<void> {
        $untimed = $task is null;
        $description = $this->mutate($description, vec[
            (string $value) ==> (
                new Mutators\EnsureDynamicContentIsHighlighted()
            )->apply($value),
            (string $value) ==>
                (new Mutators\EnsureNoPunctuation())->apply($value),
            (string $value) ==>
                (new Mutators\EnsureRelativePaths())->apply($value),
        ]);
        $descriptionWidth = self::displayWidth($description);
        await $this->output
            ->write($this->format('  '.$description.' '), false, $verbosity);
        $startTime = (float)\microtime(true);
        try {
            $value = TaskResult::Success;
            if ($task is nonnull) $value = await $task();
        } catch (\Throwable $error) {
            await $this->finish(
                $untimed,
                $startTime,
                $descriptionWidth,
                TaskResult::Failure,
                $verbosity,
            );
            throw $error;
        }
        await $this->finish(
            $untimed,
            $startTime,
            $descriptionWidth,
            $value === TaskResult::Failure
                ? TaskResult::Failure
                : (
                    $value === TaskResult::Skipped
                        ? TaskResult::Skipped
                        : TaskResult::Success
                ),
            $verbosity,
        );
    }

    private async function finish(
        bool $untimed,
        float $startTime,
        int $descriptionWidth,
        TaskResult $result,
        int $verbosity,
    ): Awaitable<void> {
        $runTime = $untimed ? '' : ' '.$this->runTimeForHumans($startTime);
        $width = Math\minva(self::terminalWidth(), 150);
        $dots = Math\maxva(
            $width - $descriptionWidth - Str\length($runTime) - 10,
            0,
        );
        await $this->output->write(
            $this->format(
                $this->style(Str\repeat('.', $dots), 'fg=gray').
                $this->style($runTime, 'fg=gray'),
            ),
            false,
            $verbosity,
        );
        await $this->output->writeln(
            $this->format(
                $result === TaskResult::Failure
                    ? ' '.$this->style('FAIL', 'fg=red;options=bold')
                    : (
                        $result === TaskResult::Skipped
                            ? ' '.
                            $this->style('SKIPPED', 'fg=yellow;options=bold')
                            : ' '.$this->style('DONE', 'fg=green;options=bold')
                    ),
            ),
            $verbosity,
        );
    }
}
