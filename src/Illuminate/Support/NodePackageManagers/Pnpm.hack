namespace Illuminate\Support\NodePackageManagers;

use type Illuminate\Support\Contracts\NodePackageManager;

// Laravel's pnpm commands.
final class Pnpm implements NodePackageManager {
    public static function matches(): bool {
        return \file_exists(\getcwd().'/pnpm-lock.yaml');
    }

    public function getRunCommand(string $command): string {
        return 'pnpm run '.$command;
    }

    public function getExecCommand(string $command): string {
        return 'pnpm dlx '.$command;
    }
}
