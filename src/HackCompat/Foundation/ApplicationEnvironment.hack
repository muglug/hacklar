namespace HackCompat\Foundation;

/**
 * The part of Laravel's application contract the scheduler and
 * ConfirmableTrait read: the environment name and whether maintenance mode
 * is on. Laravel's tests stand in for the whole contract with doubles, and
 * a console can run without a Foundation application; Hack has no doubles,
 * so those implement this narrow interface instead of every container,
 * path and provider method. Checking maintenance mode may do I/O, so it is
 * awaitable. Illuminate\Contracts\Foundation\Application extends it.
 */
interface ApplicationEnvironment {
    public function environment(): string;

    public function isDownForMaintenance(): Awaitable<bool>;
}
