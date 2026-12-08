namespace Illuminate\Support;

use type Illuminate\Support\Contracts\NodePackageManager as NodePackageManagerContract
;

/**
 * Laravel's NodePackageManager: the commands of the given package manager,
 * or of the one whose lock file is in the current directory (npm when
 * none is).
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class NodePackageManager {
    public function __construct(
        protected ?NodePackageManagerContract $packageManager = null,
    ) {}

    public function getExecCommand(string $command): string {
        return $this->packageManager()->getExecCommand($command);
    }

    public function getRunCommand(string $command): string {
        return $this->packageManager()->getRunCommand($command);
    }

    public function packageManager(): NodePackageManagerContract {
        $packageManager = $this->packageManager ?? $this->detect();
        $this->packageManager = $packageManager;
        return $packageManager;
    }

    protected function detect(): NodePackageManagerContract {
        if (NodePackageManagers\Bun::matches())
            return new NodePackageManagers\Bun();
        if (NodePackageManagers\Pnpm::matches())
            return new NodePackageManagers\Pnpm();
        if (NodePackageManagers\Yarn::matches())
            return new NodePackageManagers\Yarn();
        return new NodePackageManagers\Npm();
    }
}
