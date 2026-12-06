namespace Lara\Testing;

use namespace HH\Lib\{IO, Str};
use namespace Lara;
final class ConsoleCommand {
    public static async function run(
        \Illuminate\Console\Application $console,
        vec<string> $arguments,
        ?string $input = null,
    ): Awaitable<\Lara\Testing\ConsoleResult> {
        $output = new IO\MemoryHandle();
        $errors = new IO\MemoryHandle();
        $io = \Illuminate\Console\OutputStyle::scripted(
            new IO\MemoryHandle($input ?? ''),
            $output,
            $errors,
            $input is nonnull,
        );
        $code = await $console->run($arguments, $io);
        return new \Lara\Testing\ConsoleResult(
            $code,
            $output->getBuffer(),
            $errors->getBuffer(),
        );
    }
}

final class ConsoleResult {
    public function __construct(
        public int $code,
        public string $output,
        public string $errors,
    ) {}

    public function assertSuccessful(): this {
        return $this->assertExitCode(0);
    }

    public function assertExitCode(int $expected): this {
        invariant(
            $this->code === $expected,
            'Expected command status %d, got %d',
            $expected,
            $this->code,
        );
        return $this;
    }

    public function assertOutputContains(string $text): this {
        invariant(
            Str\contains($this->output, $text),
            'Expected command output',
        );
        return $this;
    }

    public function assertErrorContains(string $text): this {
        invariant(
            Str\contains($this->errors, $text),
            'Expected command error output',
        );
        return $this;
    }

    public function assertNoOutput(): this {
        invariant(
            $this->output === '' && $this->errors === '',
            'Expected no command output',
        );
        return $this;
    }
}
