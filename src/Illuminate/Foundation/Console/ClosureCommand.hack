namespace Illuminate\Foundation\Console;

use namespace HH\Lib\Str;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\Scheduling\{CommandParameters, Event, Schedule};

/**
 * Laravel's closure command, which Kernel::command() returns. The
 * signature is the console usage line ('greet NAME'); the closure gets
 * the arguments after the name. Laravel binds the closure to the command
 * and passes arguments by parameter name through reflection, which Hack
 * cannot do. schedule() takes the schedule, where Laravel uses the
 * Schedule facade, and there is no __call forwarding to the event.
 */
final class ClosureCommand extends \Illuminate\Console\Command {
    // The console command description.
    protected string $description = '';

    public function __construct(
        private string $usage,
        protected (function(vec<string>): Awaitable<void>) $callback,
    ) {
        $this->signature = $usage;
    }

    // The command name: the first word of the signature.
    public function getName(): string {
        return Str\split($this->usage, ' ')[0];
    }

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->command($this->usage, 0, \PHP_INT_MAX, $this->callback);
    }

    // Set the description for the command.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function purpose(string $description): this {
        return $this->describe($description);
    }

    // Set the description for the command.
    public function describe(string $description): this {
        $this->description = $description;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getDescription(): string {
        return $this->description;
    }

    // Create a new scheduled event for the command.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function schedule(
        Schedule $schedule,
        CommandParameters $parameters = dict[],
    ): Event {
        return $schedule->command($this->getName(), $parameters);
    }
}
