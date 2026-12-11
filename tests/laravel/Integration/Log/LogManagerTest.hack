namespace Hacklar\Test\Laravel\Integration\Log;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Config\Repository as Config;
use type Illuminate\Container\Container;
use type Illuminate\Log\{LogManager, Logger};
use type Illuminate\Log\Events\MessageLogged;

/**
 * Port of laravel/framework tests/Integration/Log/LogManagerTest.php.
 *
 * Channels are Hacklar\LogChannel writers rather than Monolog handlers, so
 * the handler-class assertions become checks of what each channel writes
 * and at which level. The container is a plain one with a config
 * Repository holding a "single" channel under a temporary storage path.
 * Left out: the cases about Monolog handler, formatter and processor
 * classes (testLogManagerCreatesConfiguredMonologHandler,
 * testLogManagerCreatesMonologHandlerWithConfiguredFormatter,
 * testLogManagerCreatesMonologHandlerWithProperFormatter,
 * testLogManagerCreatesMonologHandlerWithProcessors,
 * testLogManagerCreateSingleDriverWithConfiguredFormatter,
 * testLogManagerCreateDailyDriverWithConfiguredFormatter,
 * testLogManagerCreateSyslogDriverWithConfiguredFormatter), the "via"
 * custom driver and "tap" classes (testLogManagerCanUseOnDemandChannelInOnDemandStack,
 * testLogManagerCreateCustomFormatterWithTap), the channel name of a stack
 * (testLogManagerCanSetChannelNameForOnDemandStack; channels have no
 * name), FingersCrossedHandler (testWrappingHandlerInFingersCrossedWhenActionLevelIsUsed,
 * testFingersCrossedHandlerStopsRecordBufferingAfterFirstFlushByDefault,
 * testFingersCrossedHandlerCanBeConfiguredToResumeBufferingAfterFlushing), the PSR
 * logger and bound-closure cases (testDriverUsersPsrLoggerManagerReturnsLogger,
 * testCustomDriverClosureBoundObjectIsLogManager) and the backed-enum
 * cases (channel names are strings: testLogManagerCanResolveBackedEnumChannel,
 * testLogManagerCanResolveBackedEnumDriver, testSetDefaultDriverAcceptsBackedEnum,
 * testForgetChannelAcceptsBackedEnum).
 */
final class LogManagerTest extends TestCase {
    private ?Container $app = null;
    private string $storage = '';

    <<__Override>>
    protected function setUp(): void {
        $this->storage =
            \sys_get_temp_dir().'/laravel-log-'.\bin2hex(\random_bytes(6));
        $app = new Container();
        $app->instance<Config>(new Config(dict[
            'logging' => dict[
                'default' => 'single',
                'channels' => dict[
                    'single' => dict[
                        'driver' => 'single',
                        'path' => $this->storage.'/logs/laravel.log',
                    ],
                    'null' => dict[
                        'driver' => 'monolog',
                        'handler' => 'Monolog\\Handler\\NullHandler',
                    ],
                ],
            ],
        ]));
        $this->app = $app;
    }

    <<__Override>>
    protected function tearDown(): void {
        $files = \glob($this->storage.'/logs/*');
        if ($files is Traversable<_>)
            foreach ($files as $file)
                \unlink((string)$file);
        if (\is_dir($this->storage.'/logs')) \rmdir($this->storage.'/logs');
        if (\is_dir($this->storage)) \rmdir($this->storage);
    }

    private function app(): Container {
        return $this->app as nonnull;
    }

    private function config(): Config {
        return $this->app()->get<Config>();
    }

    public function testLogManagerCachesLoggerInstances(): void {
        $manager = new LogManager($this->app());
        self::assertSame(
            $manager->channel('single'),
            $manager->channel('single'),
        );
    }

    public function testLogManagerGetDefaultDriver(): void {
        $this->config()->set('logging.default', 'single');
        $manager = new LogManager($this->app());
        self::assertEmpty($manager->getChannels());
        $manager->channel();
        self::assertCount(1, $manager->getChannels());
        self::assertSame('single', $manager->getDefaultDriver());
    }

    public function testStackChannel(): void {
        $this->config()->set('logging.channels.stack', dict[
            'driver' => 'stack',
            'channels' => vec['first', 'second'],
        ]);
        $this->config()->set('logging.channels.first', dict[
            'driver' => 'single',
            'level' => 'notice',
            'path' => $this->storage.'/logs/first.log',
        ]);
        $this->config()->set('logging.channels.second', dict[
            'driver' => 'single',
            'level' => 'info',
            'path' => $this->storage.'/logs/second.log',
        ]);
        $logger = (new LogManager($this->app()))->channel('stack');
        $channels = $logger->getLogger();
        self::assertCount(2, $channels);
        self::assertSame(\Hacklar\LogLevel::NOTICE, $channels[0]['level']);
        self::assertSame(\Hacklar\LogLevel::INFO, $channels[1]['level']);

        $logger->info('only second');
        $logger->warning('both');
        self::assertStringNotContainsString(
            'only second',
            \file_get_contents($this->storage.'/logs/first.log') as string,
        );
        self::assertStringContainsString(
            'both',
            \file_get_contents($this->storage.'/logs/first.log') as string,
        );
        self::assertStringContainsString(
            'only second',
            \file_get_contents($this->storage.'/logs/second.log') as string,
        );
    }

    public function testParsingStackChannels(): void {
        $this->config()->set('logging.channels.stack', dict[
            'driver' => 'stack',
            'channels' => 'single,null',
        ]);
        $this->config()->set('logging.channels.null', dict[
            'driver' => 'single',
            'level' => 'error',
            'path' => $this->storage.'/logs/other.log',
        ]);
        $channels = (new LogManager($this->app()))->channel('stack')
            ->getLogger();
        self::assertCount(2, $channels);
        self::assertSame(\Hacklar\LogLevel::DEBUG, $channels[0]['level']);
        self::assertSame(\Hacklar\LogLevel::ERROR, $channels[1]['level']);
    }

    public function testItUtilisesTheNullDriverDuringTestsWhenNullDriverUsed(
    ): void {
        $this->config()->set('logging.default', null);
        $manager = new LogManager($this->app());
        $manager->info('Some log');
        self::assertCount(1, $manager->getChannels());
        self::assertTrue(C\contains_key($manager->getChannels(), 'null'));
        self::assertFileDoesNotExist($this->storage.'/logs/laravel.log');
    }

    public function rotatingFileDriverDataProvider(): dict<string, vec<mixed>> {
        return dict[
            'daily' => vec[
                'daily',
                'Y-m-d',
                vec['2026-01-01', '2026-01-02', '2026-01-03'],
            ],
            'monthly' =>
                vec['monthly', 'Y-m', vec['2026-01', '2026-02', '2026-03']],
        ];
    }

    <<DataProvider('rotatingFileDriverDataProvider')>>
    public function testRotatingFileDriversLogToADateStampedFileAndPruneOldOnes(
        string $driver,
        string $dateFormat,
        vec<string> $staleDates,
    ): void {
        $logs = $this->storage.'/logs';
        \mkdir($logs, 0777, true);
        $stalePaths = Vec\map(
            $staleDates,
            $date ==> $logs.'/rotating-'.$driver.'-'.$date.'.log',
        );
        foreach ($stalePaths as $stalePath)
            \file_put_contents($stalePath, 'stale');
        $this->config()->set(
            'logging.channels.rotating-'.$driver,
            dict[
                'driver' => $driver,
                'path' => $logs.'/rotating-'.$driver.'.log',
                'level' => 'warning',
                'max_files' => 3,
            ],
        );

        $logger = (new LogManager($this->app()))->channel('rotating-'.$driver);
        $logger->warning('Something went wrong');

        $expectedPath =
            $logs.'/rotating-'.$driver.'-'.\date($dateFormat).'.log';
        self::assertSame(
            \Hacklar\LogLevel::WARNING,
            $logger->getLogger()[0]['level'],
        );
        self::assertFileExists($expectedPath);
        self::assertStringContainsString(
            'Something went wrong',
            \file_get_contents($expectedPath) as string,
        );
        // max_files = 3, the oldest 4th file was deleted
        self::assertFileDoesNotExist($stalePaths[0]);
        self::assertFileExists($stalePaths[1]);
        self::assertFileExists($stalePaths[2]);
    }

    public function testLogManagerPurgeResolvedChannels(): void {
        $manager = new LogManager($this->app());
        self::assertEmpty($manager->getChannels());
        $manager->channel('single')->getLogger();
        self::assertCount(1, $manager->getChannels());
        $manager->forgetChannel('single');
        self::assertEmpty($manager->getChannels());
    }

    public function testLogManagerCanBuildOnDemandChannel(): void {
        $manager = new LogManager($this->app());
        $logger = $manager->build(dict[
            'driver' => 'single',
            'path' => $this->storage.'/logs/on-demand.log',
        ]);
        $logger->info('on demand');
        self::assertStringContainsString(
            'on demand',
            \file_get_contents($this->storage.'/logs/on-demand.log') as string,
        );
    }

    public function testItSharesContextWithAlreadyResolvedChannels(): void {
        $manager = new LogManager($this->app());
        $channel = $manager->channel('single');
        $context = new \HH\Lib\Ref(dict[]);
        $channel->listen((MessageLogged $message) ==> {
            $context->value = $message->context;
        });
        $manager->shareContext(dict['invocation-id' => 'expected-id']);
        $channel->info('xxxx');
        self::assertSame(
            dict['invocation-id' => 'expected-id'],
            $context->value,
        );
    }

    public function testItSharesContextWithFreshlyResolvedChannels(): void {
        $manager = new LogManager($this->app());
        $context = new \HH\Lib\Ref(dict[]);
        $manager->shareContext(dict['invocation-id' => 'expected-id']);
        $manager->channel('single')
            ->listen((MessageLogged $message) ==> {
                $context->value = $message->context;
            });
        $manager->channel('single')->info('xxxx');
        self::assertSame(
            dict['invocation-id' => 'expected-id'],
            $context->value,
        );
    }

    public function testContextCanBePubliclyAccessedByOtherLoggingSystems(
    ): void {
        $manager = new LogManager($this->app());
        $manager->shareContext(dict['invocation-id' => 'expected-id']);
        self::assertSame(
            dict['invocation-id' => 'expected-id'],
            $manager->sharedContext(),
        );
    }

    public function testItSharesContextWithStacksWhenTheyAreResolved(): void {
        $manager = new LogManager($this->app());
        $context = new \HH\Lib\Ref(dict[]);
        $manager->shareContext(dict['invocation-id' => 'expected-id']);
        $stack = $manager->stack(vec['single']);
        $stack->listen((MessageLogged $message) ==> {
            $context->value = $message->context;
        });
        $stack->info('xxxx');
        self::assertSame(
            dict['invocation-id' => 'expected-id'],
            $context->value,
        );
    }

    public function testItMergesSharedContextRatherThanReplacing(): void {
        $manager = new LogManager($this->app());
        $context = new \HH\Lib\Ref(dict[]);
        $manager->shareContext(dict['invocation-id' => 'expected-id']);
        $manager->shareContext(dict['invocation-start' => 1651800456]);
        $manager->channel('single')
            ->listen((MessageLogged $message) ==> {
                $context->value = $message->context;
            });
        $manager->channel('single')->info('xxxx', dict['logged' => 'context']);
        self::assertSame(
            dict[
                'invocation-id' => 'expected-id',
                'invocation-start' => 1651800456,
                'logged' => 'context',
            ],
            $context->value,
        );
        self::assertSame(
            dict[
                'invocation-id' => 'expected-id',
                'invocation-start' => 1651800456,
            ],
            $manager->sharedContext(),
        );
    }

    public function testFlushSharedContext(): void {
        $manager = new LogManager($this->app());
        $manager->shareContext(dict['foo' => 'bar']);
        self::assertSame(dict['foo' => 'bar'], $manager->sharedContext());
        $manager->flushSharedContext();
        self::assertEmpty($manager->sharedContext());
    }

    // Laravel's extend() closures receive the app and config.
    public function testCustomDriverReceivesTheChannelConfig(): void {
        $manager = new LogManager($this->app());
        $lines = new \HH\Lib\Ref(vec[]);
        $manager->extend('memory', ($_app, $config) ==> {
            $lines->value[] = 'built '.(string)($config['tag'] ?? '');
            return new Logger(\Hacklar\LogLevel::DEBUG, $line ==> {
                $lines->value[] = $line;
            });
        });
        $this->config()->set('logging.channels.custom', dict[
            'driver' => 'memory',
            'tag' => 'x',
        ]);
        $manager->channel('custom')->info('hello');
        self::assertSame('built x', $lines->value[0]);
        self::assertStringContainsString('hello', $lines->value[1]);
    }

    // Laravel falls back to the emergency logger when a channel cannot be
    // created.
    public function testUnknownChannelsUseTheEmergencyLogger(): void {
        $this->config()->set('logging.channels.emergency', dict[
            'path' => $this->storage.'/logs/emergency.log',
        ]);
        $manager = new LogManager($this->app());
        $manager->channel('missing')->info('fallback');
        $written = \file_get_contents($this->storage.'/logs/emergency.log')
            as string;
        self::assertTrue(Str\contains(
            $written,
            'Unable to create configured logger. Using emergency logger.',
        ));
        self::assertStringContainsString(
            'Log [missing] is not defined.',
            $written,
        );
        self::assertStringContainsString('fallback', $written);
    }
}

<<__EntryPoint>>
async function laravel_integration_log_log_manager_test(): Awaitable<void> {
    await (new LogManagerTest())->run();
}
