namespace Illuminate\Encryption;

use namespace HH\Lib\{Str, Vec};
use type Illuminate\Contracts\Encryption\Encrypter as EncrypterContract;
use type Illuminate\Contracts\Encryption\StringEncrypter;
use type Illuminate\Support\ServiceProvider;
use type Hacklar\EncryptionConfig;

/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class EncryptionServiceProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $this->registerEncrypter();
    }

    protected function registerEncrypter(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Encrypter>($container ==> {
                $config = $container->bound<EncryptionConfig>()
                    ? $container->get<EncryptionConfig>()
                    : new EncryptionConfig();
                return (
                    new Encrypter(
                        $this->parseKey($config->key()),
                        $config->cipher(),
                    )
                )->previousKeys(Vec\map(
                    $config->previousKeys(),
                    $key ==> $this->parseKey($key),
                ));
            });

            // Both contracts resolve through the one shared concrete binding.
            $services->bind<EncrypterContract>(
                $container ==> $container->get<Encrypter>(),
            );
            $services->bind<StringEncrypter>(
                $container ==> $container->get<Encrypter>(),
            );
        });
    }

    protected function parseKey(?string $configured): string {
        $key = $this->key($configured);
        return Str\starts_with($key, 'base64:')
            ? (\base64_decode(Str\strip_prefix($key, 'base64:')) as string)
            : $key;
    }

    protected function key(?string $configured): string {
        if ($configured is null || $configured === '' || $configured === '0') {
            throw new MissingAppKeyException();
        }
        return $configured;
    }
}
