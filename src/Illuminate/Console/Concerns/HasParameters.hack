namespace Illuminate\Console\Concerns;

use type HackCompat\Console\{InputArgument, InputOption};

/**
 * Laravel's HasParameters, used by every Command: a command declares
 * arguments and options in getArguments() and getOptions() besides its
 * signature. They return typed InputArgument and InputOption objects
 * where Laravel's return array rows. Laravel adds them to the Symfony
 * definition in specifyParameters(); here specifyParameters() returns
 * them, and Command builds the definition from them.
 */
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
