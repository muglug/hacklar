namespace Illuminate\Contracts\Foundation;

/**
 * The part of Laravel's application contract the scheduler reads: the
 * environment name and whether maintenance mode is on. Checking
 * maintenance mode may do I/O, so it is awaitable. The rest of Laravel's
 * contract (container, paths, providers, booting) lives on the concrete
 * Illuminate\Foundation\Application and is not part of this interface.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's application contract; consoles without a Foundation application implement it. */
interface Application {
    public function environment(): string;

    public function isDownForMaintenance(): Awaitable<bool>;
}
