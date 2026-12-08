namespace Illuminate\Support\NodePackageManagers;

use type Illuminate\Support\Contracts\NodePackageManager;

// Laravel's Yarn commands.
final class Yarn implements NodePackageManager {
    public static function matches(): bool {
        return \file_exists(\getcwd().'/yarn.lock');
    }

    public function getRunCommand(string $command): string {
        return 'yarn run '.$command;
    }

    public function getExecCommand(string $command): string {
        return 'yarn dlx '.$command;
    }
}
