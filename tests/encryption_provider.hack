namespace Hacklar\Test;

use type HH\Lib\Ref;
use type Illuminate\Contracts\Encryption\Encrypter as EncrypterContract;
use type Illuminate\Contracts\Encryption\StringEncrypter;
use type Illuminate\Encryption\{
    Encrypter,
    EncryptionServiceProvider,
    MissingAppKeyException,
};
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Hacklar\EncryptionConfig;

<<__EntryPoint>>
async function encryption_provider_test(): Awaitable<void> {
    await configured_encryption_provider_contract();
    missing_key_contract();
    environment_encryption_provider_contract();
    echo "Encryption service provider OK\n";
}

async function configured_encryption_provider_contract(): Awaitable<void> {
    $cipher = 'aes-128-gcm';
    $key = Encrypter::generateKey($cipher);
    $oldEncoded = Encrypter::generateKey($cipher);
    $oldRaw = 'abcdefghijklmnop';
    $payload = (new Encrypter($oldEncoded, $cipher))->encryptString('encoded');
    $rawPayload = (new Encrypter($oldRaw, $cipher))->encryptString('raw');
    $configReads = new Ref(0);
    $app = Application::configure()
        ->withServices($services ==> {
            $services->singleton<EncryptionConfig>($_container ==> {
                $configReads->value++;
                return new EncryptionConfig(
                    'base64:'.\base64_encode($key),
                    $cipher,
                    vec['base64:'.\base64_encode($oldEncoded), $oldRaw],
                );
            });
        })
        ->withProviders(vec[EncryptionServiceProvider::class])
        ->withRouting(($router, $services) ==> {
            $router->get('/ready', async $_ ==> new Response('ready', 200));
            $router->get(
                '/decrypt',
                async $_ ==> {
                    $encrypter = $services->get<StringEncrypter>();
                    return
                        new Response($encrypter->decryptString($payload), 200);
                },
            );
        })
        ->create();

    $ready = await $app->handle(new Request('GET', '/ready'));
    invariant(
        $ready->status === 200 &&
            $app->getProvider(EncryptionServiceProvider::class) is nonnull &&
            $configReads->value === 0,
        'HTTP startup registers the provider and leaves key resolution lazy',
    );
    $result = await $app->handle(new Request('GET', '/decrypt'));
    $concrete = $app->service<Encrypter>();
    $contract = $app->service<EncrypterContract>();
    $strings = $app->service<StringEncrypter>();
    invariant(
        $result->status === 200 &&
            $result->body === 'encoded' &&
            $concrete === $strings &&
            $concrete === $contract &&
            $contract->getAllKeys() === vec[$key, $oldEncoded, $oldRaw] &&
            $strings->decryptString($rawPayload) === 'raw' &&
            $configReads->value === 1,
        'Both contracts resolve the same encrypter and accept rotated keys',
    );
    invariant(
        (new Encrypter($key, $cipher))->decryptString(
            $strings->encryptString('fresh'),
        ) ===
            'fresh',
        'The current key and configured cipher encrypt new payloads',
    );

    $app->withServices($services ==> $services->forgetInstance<Encrypter>());
    $rebuilt = $app->service<EncrypterContract>();
    invariant(
        $rebuilt !== $concrete &&
            $rebuilt === $app->service<Encrypter>() &&
            $rebuilt === $app->service<StringEncrypter>(),
        'Contract resolution follows the active shared concrete binding',
    );
}

function missing_key_contract(): void {
    $app = Application::configure()
        ->withProviders(vec[EncryptionServiceProvider::class])
        ->create();
    $app->boot();

    expect_missing_key($app);
    foreach (vec['', '0'] as $key) {
        $app->withServices($services ==> {
            $services->instance<EncryptionConfig>(new EncryptionConfig($key));
        });
        expect_missing_key($app);
    }

    $key = Encrypter::generateKey('aes-256-cbc');
    $app->withServices($services ==> {
        $services->instance<EncryptionConfig>(new EncryptionConfig($key));
    });
    invariant(
        $app->service<EncrypterContract>()->getKey() === $key,
        'Failed resolution can recover after an explicit key is configured',
    );
}

function expect_missing_key(Application $app): void {
    try {
        $unexpected = $app->service<EncrypterContract>();
        invariant_violation(
            'Unexpected encryption service %s',
            \get_class($unexpected),
        );
    } catch (MissingAppKeyException $error) {
        invariant(
            $error->getMessage() ===
                'No application encryption key has been specified.',
            'An absent application key produces the canonical exception',
        );
    }
}

function environment_encryption_provider_contract(): void {
    $key = '0123456789abcdef';
    $old = 'fedcba9876543210';
    $overrides = dict[
        'APP_KEY' => 'base64:'.\base64_encode($key),
        'APP_CIPHER' => 'AES-128-CBC',
        'APP_PREVIOUS_KEYS' => $old,
    ];
    $original = dict[];
    foreach ($overrides as $name => $value) {
        $original[$name] = \getenv($name);
        \putenv($name.'='.$value);
    }

    try {
        $app = Application::configure()
            ->withServices($services ==> {
                $services->instance<EncryptionConfig>(
                    EncryptionConfig::fromEnvironment(),
                );
            })
            ->withProviders(vec[EncryptionServiceProvider::class])
            ->create();
        $app->boot();
        $legacy = EncryptionConfig::configured();
        invariant(
            $app->service<EncrypterContract>()->getAllKeys() ===
                $legacy->getAllKeys() &&
                $legacy->getAllKeys() === vec[$key, $old],
            'The environment adapter supports both typed provider and existing callers',
        );
    } finally {
        foreach ($original as $name => $value) {
            \putenv($value is string ? $name.'='.$value : $name);
        }
    }
}
