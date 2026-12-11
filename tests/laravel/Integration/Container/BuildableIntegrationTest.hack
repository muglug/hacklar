namespace Hacklar\Test\Laravel\Integration\Container;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Config\Repository;
use type Illuminate\Container\Attributes\Config;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Config\Repository as ConfigRepository;
use type Illuminate\Contracts\Container\SelfBuilding;
use type Illuminate\Validation\{ValidationException, Validator};

/**
 * Port of laravel/framework tests/Integration/Container/BuildableIntegrationTest.php.
 *
 * The container does not autowire, so the SelfBuilding class is registered
 * with bind<T>($c ==> T::newInstance($c)), as the contract describes, and
 * newInstance() resolves each #[Config] constructor argument with
 * resolveFromAttribute() where Laravel's app()->build() reflects on the
 * constructor. config() is the container's config repository, and
 * Validator::make() is a Validator with the default translator.
 */
final class BuildableIntegrationTest extends TestCase {
    public function test_build_method_can_resolve_itself_via_container(): void {
        $app = new Container();
        $config = new Repository(dict[
            'aim' => dict[
                'api_key' => 'api-key',
                'user_name' => 'cosmastech',
                'away_message' => dict[
                    'duration' => 500,
                    'body' => 'sad emo lyrics',
                ],
            ],
        ]);
        $app->instance<ConfigRepository>($config);
        $app->bind<AolInstantMessengerConfig>(
            $c ==> AolInstantMessengerConfig::newInstance($c),
        );

        $resolved = $app->make<AolInstantMessengerConfig>();

        self::assertEquals(500, $resolved->awayMessageDuration);
        self::assertSame('sad emo lyrics', $resolved->awayMessage);
        self::assertSame('api-key', $resolved->apiKey);
        self::assertSame('cosmastech', $resolved->userName);

        $config->set('aim.away_message.duration', 5);

        for ($attempt = 1; $attempt <= 2; $attempt++) {
            try {
                $app->make<AolInstantMessengerConfig>();
                self::fail(
                    'Expected a validation exception on attempt '.$attempt.'.',
                );
            } catch (ValidationException $exception) {
                $errors = $exception->errors();
                self::assertArrayHasKey('away_message.duration', $errors);
                self::assertStringContainsString(
                    '60',
                    ($errors['away_message.duration'] ?? vec[''])[0],
                );
            }
        }

        $config->set('aim.away_message.duration', 60);
        $config->set('aim.away_message.body', 'back online');

        $resolved = $app->make<AolInstantMessengerConfig>();

        self::assertEquals(60, $resolved->awayMessageDuration);
        self::assertSame('back online', $resolved->awayMessage);
        self::assertSame('api-key', $resolved->apiKey);
        self::assertSame('cosmastech', $resolved->userName);
    }
}

final class AolInstantMessengerConfig implements SelfBuilding {
    public function __construct(
        public string $apiKey,
        public string $userName,
        public int $awayMessageDuration,
        public string $awayMessage,
    ) {}

    public static function newInstance(Container $container): this {
        $aim = $container->make<ConfigRepository>()->get('aim');
        (
            new Validator(
                null,
                $aim is dict<_, _> ? dict($aim) : dict[],
                dict[
                    'api-key' => 'string',
                    'user_name' => 'string',
                    'away_message' => 'array',
                    'away_message.duration' => vec[
                        'integer',
                        'min:60',
                        'max:3600',
                    ],
                    'away_message.body' => vec['string', 'min:1'],
                ],
            )
        )->validate();

        return new static(
            (string)$container->resolveFromAttribute(new Config('aim.api_key')),
            (string)$container->resolveFromAttribute(
                new Config('aim.user_name'),
            ),
            (int)$container->resolveFromAttribute(
                new Config('aim.away_message.duration'),
            ),
            (string)$container->resolveFromAttribute(
                new Config('aim.away_message.body'),
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_container_buildable_integration_test(
): Awaitable<void> {
    await (new BuildableIntegrationTest())->run();
}
