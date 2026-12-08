namespace Illuminate\Support\NodePackageManagers;

use type Illuminate\Support\Contracts\NodePackageManager;

// Laravel's npm commands.
final class Npm implements NodePackageManager {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function matches(): bool {
        return \file_exists(\getcwd().'/package-lock.json');
    }

    public function getRunCommand(string $command): string {
        return 'npm run '.$command;
    }

    public function getExecCommand(string $command): string {
        return 'npx '.$command;
    }
}
