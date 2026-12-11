namespace Hacklar\Test\Laravel\Console\View;

use namespace HH\Lib\IO;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\{Command, OutputStyle};
use namespace Illuminate\Console\View\Components;
use type Illuminate\Console\View\TaskResult;

/**
 * Port of laravel/framework tests/Console/View/ComponentsTest.php.
 *
 * Components write to a scripted OutputStyle over in-memory handles in
 * place of BufferedOutput, and the answered output styles feed the answer
 * through the scripted input. Rendering is plain text for undecorated
 * output, as Termwind's is, and render() returns an awaitable. Tasks
 * return TaskResult in place of MigrationResult, which the database
 * branch owns.
 * Added: asking with a default and a multiline answer, read to the end
 * of input. Decorated output writes ANSI sequences, a status line opens a
 * new block only when needed, and commands expose the factory.
 */
final class ComponentsTest extends TestCase {
    public async function testAlert(): Awaitable<void> {
        list($style, $output) = self::buffered();

        await (new Components\Alert($style))
            ->render('The application is in the [production] environment');

        self::assertStringContainsString(
            'THE APPLICATION IS IN THE [PRODUCTION] ENVIRONMENT.',
            $output->getBuffer(),
        );
    }

    public async function testBulletList(): Awaitable<void> {
        list($style, $output) = self::buffered();

        await (new Components\BulletList($style))->render(vec[
            'ls -la',
            'php artisan inspire',
        ]);

        $output = $output->getBuffer();

        self::assertStringContainsString('⇂ ls -la', $output);
        self::assertStringContainsString('⇂ php artisan inspire', $output);
    }

    public async function testSuccess(): Awaitable<void> {
        list($style, $output) = self::buffered();

        await (new Components\Success($style))
            ->render('The application is in the [production] environment');

        self::assertStringContainsString(
            'SUCCESS  The application is in the [production] environment.',
            $output->getBuffer(),
        );
    }

    public async function testError(): Awaitable<void> {
        list($style, $output) = self::buffered();

        await (new Components\Error($style))
            ->render('The application is in the [production] environment');

        self::assertStringContainsString(
            'ERROR  The application is in the [production] environment.',
            $output->getBuffer(),
        );
    }

    public async function testInfo(): Awaitable<void> {
        list($style, $output) = self::buffered();

        await (new Components\Info($style))
            ->render('The application is in the [production] environment');

        self::assertStringContainsString(
            'INFO  The application is in the [production] environment.',
            $output->getBuffer(),
        );
    }

    public async function testConfirm(): Awaitable<void> {
        $result =
            await (new Components\Confirm(self::outputStyleWithAnswer('')))
                ->render('Question?');
        self::assertFalse($result);

        $result =
            await (new Components\Confirm(self::outputStyleWithAnswer('')))
                ->render('Question?', true);
        self::assertTrue($result);
    }

    public async function testChoice(): Awaitable<void> {
        $result =
            await (new Components\Choice(self::outputStyleWithAnswer('a')))
                ->render('Question?', vec['a', 'b']);
        self::assertSame('a', $result);
    }

    public async function testAsk(): Awaitable<void> {
        $result = await (new Components\Ask(self::outputStyleWithAnswer('')))
            ->render('Question?', 'default');
        self::assertSame('default', $result);

        $result =
            await (new Components\Ask(self::outputStyleWithAnswer("one\ntwo")))
                ->render('Question?');
        self::assertSame('one', $result);
    }

    public async function testAskMultiline(): Awaitable<void> {
        $output = new IO\MemoryHandle();
        $style = OutputStyle::scripted(
            new IO\MemoryHandle("  first line\nsecond line\n\nthird\n"),
            $output,
            new IO\MemoryHandle(),
            true,
        );
        $result =
            await (new Components\Ask($style))->render('Question?', null, true);
        self::assertSame("first line\nsecond line\n\nthird", $result);
        self::assertStringContainsString('Ctrl+D', $output->getBuffer());

        $result =
            await (new Components\Factory(self::outputStyleWithAnswer('')))
                ->ask('Question?', 'default', true);
        self::assertSame('default', $result);
    }

    public async function testTask(): Awaitable<void> {
        list($style, $output) = self::buffered();

        await (new Components\Task($style))
            ->render('My task', async () ==> TaskResult::Success);
        $result = self::fetch($output);
        self::assertStringContainsString('My task', $result);
        self::assertStringContainsString('DONE', $result);

        await (new Components\Task($style))
            ->render('My task', async () ==> TaskResult::Failure);
        $result = self::fetch($output);
        self::assertStringContainsString('My task', $result);
        self::assertStringContainsString('FAIL', $result);

        await (new Components\Task($style))
            ->render('My task', async () ==> TaskResult::Skipped);
        $result = self::fetch($output);
        self::assertStringContainsString('My task', $result);
        self::assertStringContainsString('SKIPPED', $result);
    }

    public async function testTwoColumnDetail(): Awaitable<void> {
        list($style, $output) = self::buffered();

        await (new Components\TwoColumnDetail($style))
            ->render('First', 'Second');
        $result = $output->getBuffer();
        self::assertStringContainsString('First', $result);
        self::assertStringContainsString('Second', $result);
    }

    public async function testTwoColumnDetailPreservesTrailingPunctuationInValue(
    ): Awaitable<void> {
        list($style, $output) = self::buffered();

        await (new Components\TwoColumnDetail($style))->render('Key', 'value!');
        $result = $output->getBuffer();
        self::assertStringContainsString('value!', $result);
    }

    public async function testWarn(): Awaitable<void> {
        list($style, $output) = self::buffered();

        await (new Components\Warn($style))
            ->render('The application is in the [production] environment');

        self::assertStringContainsString(
            'WARN  The application is in the [production] environment.',
            $output->getBuffer(),
        );
    }

    public async function testTaskWritesFailBeforeRethrowing(
    ): Awaitable<void> {
        list($style, $output) = self::buffered();

        await self::assertThrowsAsync(
            \RuntimeException::class,
            async () ==> {
                await (new Components\Task($style))->render(
                    'Broken task.',
                    async () ==> {
                        throw new \RuntimeException('boom');
                    },
                );
            },
            'boom',
        );
        $result = $output->getBuffer();
        self::assertStringContainsString('  Broken task ', $result);
        self::assertStringContainsString(' FAIL', $result);
    }

    public async function testLineStartsANewBlockOnlyWhenNeeded(
    ): Awaitable<void> {
        list($style, $output) = self::buffered();

        await (new Components\Info($style))->render('First');
        await (new Components\Info($style))->render('Second');

        self::assertSame(
            "\n   INFO  First.\n\n   INFO  Second.\n\n",
            $output->getBuffer(),
        );
    }

    public async function testDecoratedOutputUsesAnsiStyles(): Awaitable<void> {
        $output = new IO\MemoryHandle();
        $style = new OutputStyle(
            new IO\MemoryHandle(),
            $output,
            new IO\MemoryHandle(),
            false,
            0,
            true,
        );

        await (new Components\Error($style))->render('Run [migrate]');

        self::assertSame(
            "\n  \e[41;37m ERROR \e[0m Run \e[1m[migrate]\e[0m.\n\n",
            $output->getBuffer(),
        );
    }

    public async function testBulletListDropsTrailingPunctuation(
    ): Awaitable<void> {
        list($style, $output) = self::buffered();

        await (new Components\BulletList($style))->render(vec['Done.']);

        self::assertSame("  ⇂ Done\n", $output->getBuffer());
    }

    public async function testCommandsExposeTheFactory(): Awaitable<void> {
        list($style, $output) = self::buffered();
        $command = new ComponentsTestCommand();
        $command->setOutput($style);

        await $command->outputComponents()->info('Ready');
        await $command->report();

        self::assertSame(
            "\n   INFO  Ready.\n\n   WARN  Careful.\n\n",
            $output->getBuffer(),
        );
    }

    private static function buffered(): (OutputStyle, IO\MemoryHandle) {
        $output = new IO\MemoryHandle();
        return tuple(
            OutputStyle::scripted(
                new IO\MemoryHandle(),
                $output,
                new IO\MemoryHandle(),
                false,
            ),
            $output,
        );
    }

    // BufferedOutput::fetch(): the output so far, which is then cleared.
    private static function fetch(IO\MemoryHandle $output): string {
        $buffer = $output->getBuffer();
        $output->reset();
        return $buffer;
    }

    private static function outputStyleWithAnswer(string $answer): OutputStyle {
        return OutputStyle::scripted(
            new IO\MemoryHandle($answer."\n"),
            new IO\MemoryHandle(),
            new IO\MemoryHandle(),
            true,
        );
    }
}

final class ComponentsTestCommand extends Command {
    <<__Override>>
    public function register(\Illuminate\Console\Application $_artisan): void {}

    public function report(): Awaitable<void> {
        return $this->components->warn('Careful');
    }
}

<<__EntryPoint>>
async function laravel_console_view_components_test(): Awaitable<void> {
    await (new ComponentsTest())->run();
}
