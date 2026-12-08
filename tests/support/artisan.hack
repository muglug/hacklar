namespace Hacklar\Test\Support;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Console\Application as ConsoleApplication;
use type Illuminate\Contracts\Console\Kernel as KernelContract;
use type Illuminate\Testing\PendingCommand;

case type Console = ConsoleApplication | KernelContract;

// A PendingCommand for an argument vector run by a console registry or
// kernel that no application container holds, as the feature scripts
// under tests/ build them.
function artisan(Console $console, vec<string> $arguments): PendingCommand {
    $services = new \Illuminate\Container\Container();
    $services->instance<KernelContract>(
        $console is ConsoleApplication
            ? new \Illuminate\Foundation\Console\Kernel(() ==> $console)
            : $console,
    );
    return new PendingCommand(
        $services,
        C\firstx($arguments),
        Vec\drop($arguments, 1),
    );
}
