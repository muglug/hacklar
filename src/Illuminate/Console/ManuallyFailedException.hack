namespace Illuminate\Console;

// A command failure its handler raised itself; the console application
// prints the message and exits with 1, as for Command::fail().
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's exception is extensible. */
class ManuallyFailedException extends \RuntimeException {}
