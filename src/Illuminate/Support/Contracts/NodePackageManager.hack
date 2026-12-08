namespace Illuminate\Support\Contracts;

// Laravel's contract for a Node package manager's commands.
interface NodePackageManager {
    // Whether the current directory uses this package manager.
    public static function matches(): bool;

    public function getRunCommand(string $command): string;

    public function getExecCommand(string $command): string;
}
