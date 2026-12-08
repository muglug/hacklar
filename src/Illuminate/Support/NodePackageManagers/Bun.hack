namespace Illuminate\Support\NodePackageManagers;

use type Illuminate\Support\Contracts\NodePackageManager;

// Laravel's Bun commands.
final class Bun implements NodePackageManager {
    public static function matches(): bool {
        return \HH\Lib\C\any(
            vec['bun.lock', 'bun.lockb'],
            $lockFile ==> \file_exists(\getcwd().'/'.$lockFile),
        );
    }

    public function getRunCommand(string $command): string {
        return 'bun run '.$command;
    }

    public function getExecCommand(string $command): string {
        return 'bunx '.$command;
    }
}
