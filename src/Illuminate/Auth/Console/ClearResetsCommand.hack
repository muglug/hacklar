namespace Illuminate\Auth\Console;

use type Illuminate\Auth\Passwords\PasswordBrokerManager;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\CommandInput;
use type Illuminate\Contracts\Auth\CanResetPassword;

/**
 * Laravel's auth:clear-resets command. Laravel resolves the broker manager
 * as auth.password from the container; here the command is constructed
 * with it.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class ClearResetsCommand<TUser as CanResetPassword>
    extends \Illuminate\Console\Command {
    public function __construct(
        protected PasswordBrokerManager<TUser> $passwords,
    ) {}

    public function register(Artisan $artisan): void {
        $artisan->options(
            'auth:clear-resets [name]',
            0,
            1,
            dict[],
            $input ==> $this->handle($input),
        );
    }

    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        await $this->passwords
            ->broker($this->argument(0))
            ->getRepository()
            ->deleteExpired();
        await $this->info(
            'Expired password reset tokens cleared successfully.',
        );
    }
}
