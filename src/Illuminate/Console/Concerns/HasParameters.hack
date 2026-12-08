namespace Illuminate\Console\Concerns;

use type HackCompat\Console\{InputArgument, InputOption};

/**
 * Laravel's HasParameters: a command declares arguments and options in
 * getArguments() and getOptions() besides its signature. Laravel adds
 * them to the Symfony definition in specifyParameters(); here
 * Command::registerSignature() adds them to the registration, and
 * specifyParameters() returns them.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait HasParameters {
    // Specify the arguments and options on the command.
    protected function specifyParameters(
    ): (vec<InputArgument>, vec<InputOption>) {
        return tuple($this->getArguments(), $this->getOptions());
    }

    // Get the console command arguments.
    protected function getArguments(): vec<InputArgument> {
        return vec[];
    }

    // Get the console command options.
    protected function getOptions(): vec<InputOption> {
        return vec[];
    }
}
