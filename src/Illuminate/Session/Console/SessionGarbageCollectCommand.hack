namespace Illuminate\Session\Console;

use type Illuminate\Console\Application as Artisan;
use type Illuminate\Session\SessionManager;

/**
 * Laravel's session:garbage-collect command: runs the default session
 * handler's garbage collector over sessions older than the configured
 * lifetime (session.lifetime, in minutes). The manager is a constructor
 * argument where Laravel resolves "session" from the container, and its
 * driver() is the handler itself (see SessionManager).
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API: applications register it with their session manager. */
final class SessionGarbageCollectCommand extends \Illuminate\Console\Command {
    public function __construct(protected SessionManager $session) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'session:garbage-collect',
            0,
            0,
            dict[],
            async $input ==> {
                $this->setInput($input);
                await $this->handle();
            },
        );
    }

    // Execute the console command.
    public async function handle(): Awaitable<void> {
        await $this->session
            ->driver()
            ->gc(($this->session->getSessionConfig()['lifetime'] ?? 120) * 60);

        await $this->components
            ->info('Session garbage collector ran successfully.');
    }
}
