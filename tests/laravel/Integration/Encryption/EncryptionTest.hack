namespace Hacklar\Test\Laravel\Integration\Encryption;

use type Hacklar\EncryptionConfig;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Encryption\{Encrypter, EncryptionServiceProvider};
use type Illuminate\Foundation\Application;

/**
 * Port of laravel/framework tests/Integration/Encryption/EncryptionTest.php.
 *
 * The app.key config is the EncryptionConfig bound in the application, and
 * the 'encrypter' binding is the Encrypter class the provider registers.
 */
final class EncryptionTest extends TestCase {
    private static function app(?string $key): Application {
        $app = Application::configure((string)\sys_get_temp_dir())
            ->withServices($services ==> {
                $services->instance<EncryptionConfig>(
                    new EncryptionConfig($key),
                );
            })
            ->create();
        $app->register(new EncryptionServiceProvider($app));
        return $app;
    }

    public function testEncryptionProviderBind(): void {
        $app = self::app('base64:IUHRqAQ99pZ0A1MPjbuv1D6ff3jxv0GIvS2qIW4JNU4=');

        self::assertInstanceOf(Encrypter::class, $app->make<Encrypter>());
    }

    public function testEncryptionWillNotBeInstantiableWhenMissingAppKey(
    ): void {
        $app = self::app(null);

        self::assertThrows(
            \RuntimeException::class,
            () ==> $app->make<Encrypter>(),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_encryption_encryption_test(
): Awaitable<void> {
    await (new EncryptionTest())->run();
}
