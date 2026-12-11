namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\Contracts\NodePackageManager as NodePackageManagerContract
;
use type Illuminate\Support\NodePackageManager;
use type Illuminate\Support\NodePackageManagers\{Bun, Npm, Pnpm, Yarn};

/**
 * Port of laravel/framework tests/Support/SupportNodePackageManagerTest.php.
 * Every test is ported. The temporary directory setup each case repeats is
 * the inDirectory() helper, and the anonymous package manager is a named
 * class.
 */
final class SupportNodePackageManagerTest extends TestCase {
    public function testNpmRunCommand(): void {
        self::assertSame('npm run dev', (new Npm())->getRunCommand('dev'));
    }
    public function testNpmExecCommand(): void {
        self::assertSame(
            'npx concurrently',
            (new Npm())->getExecCommand('concurrently'),
        );
    }
    public function testNpmMatches(): void {
        self::inDirectory(
            vec['package-lock.json'],
            () ==> self::assertTrue(Npm::matches()),
        );
    }
    public function testNpmDoesNotMatchWithoutLockFile(): void {
        self::inDirectory(vec[], () ==> self::assertFalse(Npm::matches()));
    }
    public function testYarnRunCommand(): void {
        self::assertSame('yarn run dev', (new Yarn())->getRunCommand('dev'));
    }
    public function testYarnExecCommand(): void {
        self::assertSame(
            'yarn dlx concurrently',
            (new Yarn())->getExecCommand('concurrently'),
        );
    }
    public function testYarnMatches(): void {
        self::inDirectory(
            vec['yarn.lock'],
            () ==> self::assertTrue(Yarn::matches()),
        );
    }
    public function testPnpmRunCommand(): void {
        self::assertSame('pnpm run dev', (new Pnpm())->getRunCommand('dev'));
    }
    public function testPnpmExecCommand(): void {
        self::assertSame(
            'pnpm dlx concurrently',
            (new Pnpm())->getExecCommand('concurrently'),
        );
    }
    public function testPnpmMatches(): void {
        self::inDirectory(
            vec['pnpm-lock.yaml'],
            () ==> self::assertTrue(Pnpm::matches()),
        );
    }
    public function testBunRunCommand(): void {
        self::assertSame('bun run dev', (new Bun())->getRunCommand('dev'));
    }
    public function testBunExecCommand(): void {
        self::assertSame(
            'bunx concurrently',
            (new Bun())->getExecCommand('concurrently'),
        );
    }
    public function testBunMatchesWithBunLock(): void {
        self::inDirectory(
            vec['bun.lock'],
            () ==> self::assertTrue(Bun::matches()),
        );
    }
    public function testBunMatchesWithBunLockb(): void {
        self::inDirectory(
            vec['bun.lockb'],
            () ==> self::assertTrue(Bun::matches()),
        );
    }

    public function testManagerDelegatesToInjectedPackageManager(): void {
        $manager = new NodePackageManager(new CustomPackageManager());

        self::assertSame('custom run dev', $manager->getRunCommand('dev'));
        self::assertSame('custom exec vite', $manager->getExecCommand('vite'));
    }

    public function testManagerDetectsPackageManagerWhenNoneInjected(): void {
        self::inDirectory(
            vec['package-lock.json'],
            () ==> {
                $manager = new NodePackageManager();

                self::assertSame('npm run dev', $manager->getRunCommand('dev'));
                self::assertSame('npx vite', $manager->getExecCommand('vite'));
            },
        );
    }

    public function testDetectionPriorityBunOverNpm(): void {
        self::inDirectory(
            vec['bun.lock', 'package-lock.json'],
            () ==> {
                $manager = new NodePackageManager();

                self::assertSame('bun run dev', $manager->getRunCommand('dev'));
            },
        );
    }

    public function testDetectionFallsBackToNpm(): void {
        self::inDirectory(vec[], () ==> {
            $manager = new NodePackageManager();

            self::assertSame('npm run dev', $manager->getRunCommand('dev'));
        });
    }

    // Runs the callback in a new temporary directory holding the files.
    private static function inDirectory(
        vec<string> $files,
        (function(): void) $callback,
    ): void {
        $dir = \sys_get_temp_dir().'/npm_test_'.\bin2hex(\random_bytes(6));
        \mkdir($dir);
        foreach ($files as $file)
            \touch($dir.'/'.$file);
        $original = \getcwd() as string;
        \chdir($dir);
        try {
            $callback();
        } finally {
            \chdir($original);
            foreach ($files as $file)
                \unlink($dir.'/'.$file);
            \rmdir($dir);
        }
    }

    public function testPackageManagerMethodReturnsDetectedManager(): void {
        self::inDirectory(
            vec['yarn.lock'],
            () ==> {
                self::assertInstanceOf(
                    Yarn::class,
                    (new NodePackageManager())->packageManager(),
                );
            },
        );
    }
}

final class CustomPackageManager implements NodePackageManagerContract {
    public static function matches(): bool {
        return true;
    }

    public function getRunCommand(string $command): string {
        return 'custom run '.$command;
    }

    public function getExecCommand(string $command): string {
        return 'custom exec '.$command;
    }
}

<<__EntryPoint>>
async function laravel_support_node_package_manager_test(): Awaitable<void> {
    await (new SupportNodePackageManagerTest())->run();
}
