namespace Hacklar\Test\Laravel\Foundation\Bootstrap;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Bootstrap\LoadEnvironmentVariables;
use type Illuminate\Support\Env;

/**
 * Port of laravel/framework tests/Foundation/Bootstrap/LoadEnvironmentVariablesTest.php.
 *
 * Laravel mocks the application with jmac/double; here a real
 * Application points its environment path at a temporary directory
 * holding the .env fixture. Env::load only sets the process
 * environment (putenv), so the $_ENV and $_SERVER assertions are
 * dropped, and env('FOO') is Env::get('FOO', '').
 * Nothing else is left out.
 */
final class LoadEnvironmentVariablesTest extends TestCase {
    private string $directory = '';

    <<__Override>>
    protected function setUp(): void {
        $this->directory = (string)\sys_get_temp_dir().
            '/hacklar-load-env-'.
            \bin2hex(\random_bytes(6));
        \mkdir($this->directory);
        \file_put_contents($this->directory.'/.env', "FOO=BAR\n");
    }

    <<__Override>>
    protected function tearDown(): void {
        \putenv('FOO');
        \unlink($this->directory.'/.env');
        \rmdir($this->directory);
    }

    private function app(string $file): Application {
        return (new Application($this->directory))
            ->useEnvironmentPath($this->directory)
            ->loadEnvironmentFrom($file);
    }

    public function testCanLoad(): void {
        (new LoadEnvironmentVariables())->bootstrap($this->app('.env'));

        self::assertSame('BAR', Env::get('FOO', ''));
        self::assertSame('BAR', \getenv('FOO'));
    }

    public function testCanFailSilent(): void {
        (new LoadEnvironmentVariables())->bootstrap($this->app('BAD_FILE'));

        self::assertFalse(\getenv('FOO'));
    }
}

<<__EntryPoint>>
async function laravel_foundation_bootstrap_load_environment_variables_test(
): Awaitable<void> {
    await (new LoadEnvironmentVariablesTest())->run();
}
