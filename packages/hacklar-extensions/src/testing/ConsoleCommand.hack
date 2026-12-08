namespace Hacklar\Testing;

use namespace HH\Lib\{IO, Str};
use type Illuminate\Console\Application as ConsoleApplication;
use type Illuminate\Contracts\Console\Kernel as KernelContract;
use type Illuminate\Foundation\Console\Kernel;

case type ConsoleRunner = ConsoleApplication | KernelContract;

final class ConsoleCommand {
    public static async function run(
        ConsoleRunner $console,
        vec<string> $arguments,
        ?string $input = null,
    ): Awaitable<\Hacklar\Testing\ConsoleResult> {
        $output = new IO\MemoryHandle();
        $errors = new IO\MemoryHandle();
        $io = \Illuminate\Console\OutputStyle::scripted(
            new IO\MemoryHandle($input ?? ''),
            $output,
            $errors,
            $input is nonnull,
        );
        $kernel = $console is ConsoleApplication
            ? new Kernel(() ==> $console)
            : $console;
        $code = await $kernel->handle($arguments, $io);
        await $kernel->terminate($arguments, $code);
        return new \Hacklar\Testing\ConsoleResult(
            $code,
            $output->getBuffer(),
            $errors->getBuffer(),
        );
    }
}
