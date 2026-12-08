namespace HackCompat\Console;

use namespace HH\Lib\{C, Math, Str, Vec};
use type Illuminate\Console\OutputStyle;

/**
 * Plain-text renderings of the Laravel console components the database
 * commands and migrator write through $this->components (Info, Warn, Error,
 * TwoColumnDetail, Task and BulletList), 80 columns wide and without colour.
 * Laravel's component factory dispatches through __call, so these are
 * explicit functions.
 */
final abstract class Components {
    // The lines of a plain text table with columns padded to their
    // widest cell, as Command::table() writes it.
    public static function tableLines(
        vec<string> $headers,
        vec<vec<string>> $rows,
    ): vec<string> {
        $all = Vec\concat(vec[$headers], $rows);
        $columns = Math\max(Vec\map($all, $row ==> C\count($row))) ?? 0;
        $widths = Vec\map(
            Vec\range(0, $columns - 1),
            $column ==> Math\max(
                Vec\map($all, $row ==> Str\length($row[$column] ?? '')),
            ) ??
                0,
        );
        $rule = '+'.
            Str\join(
                Vec\map($widths, $width ==> Str\repeat('-', $width + 2)),
                '+',
            ).
            '+';
        $render = (vec<string> $row) ==> '| '.
            Str\join(
                Vec\map_with_key(
                    $widths,
                    ($column, $width) ==>
                        Str\pad_right($row[$column] ?? '', $width),
                ),
                ' | ',
            ).
            ' |';
        return Vec\concat(
            vec[$rule, $render($headers), $rule],
            Vec\map($rows, $render),
            vec[$rule],
        );
    }

    public static async function info(
        OutputStyle $output,
        string $message,
    ): Awaitable<void> {
        await self::block($output, 'INFO', $message);
    }

    public static async function warn(
        OutputStyle $output,
        string $message,
    ): Awaitable<void> {
        await self::block($output, 'WARN', $message);
    }

    public static async function error(
        OutputStyle $output,
        string $message,
    ): Awaitable<void> {
        await $output->newLine();
        await $output->error('   ERROR  '.self::punctuated($message));
        await $output->newLine();
    }

    public static async function twoColumnDetail(
        OutputStyle $output,
        string $first,
        ?string $second = null,
    ): Awaitable<void> {
        $dots = Math\maxva(
            1,
            80 - Str\length($first) - Str\length($second ?? '') - 6,
        );
        await $output->writeln(
            '  '.
            $first.
            ' '.
            Str\repeat('.', $dots).
            ($second is null ? '' : ' '.$second),
        );
    }

    // Runs $task and writes its name, run time and result: DONE when it
    // returns true or null, FAIL when it returns false or throws.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public static async function task<T>(
        OutputStyle $output,
        string $description,
        (function(): Awaitable<T>) $task,
        (function(T): string) $label,
    ): Awaitable<T> {
        $startedAt = (float)\microtime(true);
        $result = 'FAIL';
        try {
            $value = await $task();
            $result = $label($value);
            return $value;
        } finally {
            $runTime = Str\format_number(
                ((float)\microtime(true) - $startedAt) * 1000.0,
                2,
            ).
                'ms';
            await self::twoColumnDetail(
                $output,
                $description,
                $runTime.' '.$result,
            );
        }
    }

    public static async function bulletList(
        OutputStyle $output,
        vec<string> $elements,
    ): Awaitable<void> {
        foreach ($elements as $element)
            await $output->writeln('  ⇂ '.$element);
        await $output->newLine();
    }

    private static async function block(
        OutputStyle $output,
        string $label,
        string $message,
    ): Awaitable<void> {
        await $output->newLine();
        await $output->writeln('   '.$label.'  '.self::punctuated($message));
        await $output->newLine();
    }

    private static function punctuated(string $message): string {
        return Str\ends_with($message, '.') ||
            Str\ends_with($message, '!') ||
            Str\ends_with($message, '?')
            ? $message
            : $message.'.';
    }
}
