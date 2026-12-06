namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\Vec;
use type Illuminate\Foundation\Console\Kernel;

<<__EntryPoint>>
async function console_test(): Awaitable<void> {
    $cli = new \Illuminate\Console\Application();
    $cli->interactive('filter', 0, 0, async ($_, $io) ==> {
        while (true) {
            $line = await $io->readLine();
            if ($line is null) break;
            await $io->line($line);
        }
        await $io->error('end');
    });
    $cli->interactive('prompt', 0, 0, async ($_, $io) ==> {
        $name = await $io->ask('Name?', 'guest');
        await $io->line('Hello '.$name);
    });
    $cli->interactive('secret', 0, 0, async ($_, $io) ==> {
        $answer = await $io->secret(
            'Passphrase?',
            'private fallback',
            $value ==> \HH\Lib\Str\length($value) >= 8 ? null : 'Too short',
        );
        invariant(
            $answer === 'private fallback' || $answer === 'rocket-salmon',
            'Unexpected test passphrase',
        );
        await $io->line('Accepted');
    });
    $cli->interactive('secret-required', 0, 0, async ($_, $io) ==> {
        await $io->secret('Passphrase?');
    });
    $cli->withTicks(new Hacklar\Ticks(
        new \Illuminate\Container\Container(),
        new \Illuminate\Log\Logger(Hacklar\LogLevel::ERROR, $_ ==> {}),
    ));
    $cli->longRunning('secret-worker', 0, 0, async ($_, $io, $_scope) ==> {
        await $io->secret('Passphrase?');
    });
    $cli->interactive('progress', 0, 0, async ($_, $io) ==> {
        await $io->progressEach(
            vec['one', 'two'],
            'Import',
            async (string $item, Hacklar\ConsoleProgress $progress) ==> {
                await $progress->label($item);
                if ($item === 'two') await $io->error('result logged');
            },
        );
        $value = await $io->spin('Refresh', async () ==> {
            await \HH\Asio\usleep(190000);
            return 'ready';
        });
        await $io->line($value);
    });
    $cli->interactive('progress-recover', 0, 0, async ($_, $io) ==> {
        try {
            await $io->spin('Refresh', async () ==> {
                throw new \DomainException('Fixture failure');
            });
        } catch (\DomainException $_) {
            $display = await $io->progress(0, 'Empty');
            await $display->finish('Recovered');
        }
    });
    $args = \HH\global_get('argv') as vec<_>;
    $arguments = Vec\map(Vec\drop($args, 1), $arg ==> $arg as string);
    $kernel = new Kernel(() ==> $cli);
    $status = await $kernel->handle($arguments);
    await $kernel->terminate($arguments, $status);
    exit($status);
}
