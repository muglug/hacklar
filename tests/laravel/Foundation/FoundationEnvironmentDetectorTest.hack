namespace Hacklar\Test\Laravel\Foundation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\EnvironmentDetector;

/**
 * Port of laravel/framework tests/Foundation/FoundationEnvironmentDetectorTest.php.
 *
 * The console arguments are a vec<string>. Nothing is left out.
 */
final class FoundationEnvironmentDetectorTest extends TestCase {
    public function testClosureCanBeUsedForCustomEnvironmentDetection(): void {
        $env = new EnvironmentDetector();
        self::assertSame('foobar', $env->detect(() ==> 'foobar'));
    }

    public function testConsoleEnvironmentDetection(): void {
        $env = new EnvironmentDetector();
        self::assertSame(
            'local',
            $env->detect(() ==> 'foobar', vec['--env=local']),
        );
    }

    public function testConsoleEnvironmentDetectionSeparatedWithSpace(): void {
        $env = new EnvironmentDetector();
        self::assertSame(
            'local',
            $env->detect(() ==> 'foobar', vec['--env', 'local']),
        );
    }

    public function testConsoleEnvironmentDetectionWithNoValue(): void {
        $env = new EnvironmentDetector();
        self::assertSame('foobar', $env->detect(() ==> 'foobar', vec['--env']));
    }

    public function testConsoleEnvironmentDetectionDoesNotUseArgumentThatStartsWithEnv(
    ): void {
        $env = new EnvironmentDetector();
        self::assertSame(
            'foobar',
            $env->detect(() ==> 'foobar', vec['--envelope=mail']),
        );
    }

    public function testConsoleEnvironmentDetectionDoesNotUseArgumentThatStartsWithEnvSeparatedWithSpace(
    ): void {
        $env = new EnvironmentDetector();
        self::assertSame(
            'foobar',
            $env->detect(() ==> 'foobar', vec['--envelope', 'mail']),
        );
    }

    public function testConsoleEnvironmentDetectionDoesNotUseArgumentThatStartsWithEnvWithNoValue(
    ): void {
        $env = new EnvironmentDetector();
        self::assertSame(
            'foobar',
            $env->detect(() ==> 'foobar', vec['--envelope']),
        );
    }
}

<<__EntryPoint>>
async function laravel_foundation_environment_detector_test(): Awaitable<void> {
    await (new FoundationEnvironmentDetectorTest())->run();
}
