namespace App;

// What the scheduler asks of the application when the console runs
// without a Foundation application: the environment name and whether
// maintenance mode is on.
final class ConsoleEnvironment
    implements \HackCompat\Foundation\ApplicationEnvironment {
    public function environment(): string {
        return setting('APP_ENV', 'production');
    }

    public async function isDownForMaintenance(): Awaitable<bool> {
        return maintenance()->response() is nonnull;
    }
}
