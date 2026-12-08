namespace Hacklar\Test\Laravel\Integration\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Support\{InstanceConfig, MultipleInstanceManager};

final class MultipleInstanceManagerTestInstance {
    public function __construct(public InstanceConfig $config) {}
}

/**
 * The upstream Fixtures\MultipleInstanceManager: the createFooDriver,
 * createBarDriver and createMysqlDatabaseConnectionDriver methods become
 * the cases of createNamedInstance().
 */
final class MultipleInstanceManagerTestManager
    extends MultipleInstanceManager<nonnull> {
    protected string $defaultInstance = 'foo';

    <<__Override>>
    protected function createNamedInstance(
        string $driver,
        InstanceConfig $config,
    ): nonnull {
        switch ($driver) {
            case 'foo':
            case 'bar':
            case 'mysql_database-connection':
                return new MultipleInstanceManagerTestInstance($config);
            default:
                return parent::createNamedInstance($driver, $config);
        }
    }

    <<__Override>>
    public function getDefaultInstance(): string {
        return $this->defaultInstance;
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Required by the base class. */
    <<__Override>>
    public function setDefaultInstance(string $name): void {
        $this->defaultInstance = $name;
    }

    <<__Override>>
    public function getInstanceConfig(string $name): ?InstanceConfig {
        switch ($name) {
            case 'foo':
                return dict['driver' => 'foo', 'foo-option' => 'option-value'];
            case 'bar':
                return dict['driver' => 'bar', 'bar-option' => 'option-value'];
            case 'mysql_database-connection':
                return dict[
                    'driver' => 'mysql_database-connection',
                    'mysql_database-connection-option' => 'option-value',
                ];
            case 'custom':
                return dict['driver' => 'custom'];
            default:
                return dict[];
        }
    }
}

/**
 * Port of laravel/framework tests/Integration/Support/MultipleInstanceManagerTest.php.
 *
 * Hack closures cannot be rebound, so the custom creator of
 * test_custom_driver_closure_bound_object_is_multiple_instance_manager
 * captures the manager instead of returning $this.
 */
final class MultipleInstanceManagerTest extends TestCase {
    public function test_configurable_instances_can_be_resolved(): void {
        $manager = new MultipleInstanceManagerTestManager(new Container());

        $fooInstance = $manager->instance('foo')
            as MultipleInstanceManagerTestInstance;
        self::assertSame(
            'option-value',
            $fooInstance->config['foo-option'] ?? null,
        );

        $barInstance = $manager->instance('bar')
            as MultipleInstanceManagerTestInstance;
        self::assertSame(
            'option-value',
            $barInstance->config['bar-option'] ?? null,
        );

        $mysqlInstance = $manager->instance('mysql_database-connection')
            as MultipleInstanceManagerTestInstance;
        self::assertSame(
            'option-value',
            $mysqlInstance->config['mysql_database-connection-option'] ?? null,
        );

        self::assertSame($fooInstance, $manager->instance('foo'));
        self::assertSame($barInstance, $manager->instance('bar'));
        self::assertSame(
            $mysqlInstance,
            $manager->instance('mysql_database-connection'),
        );
    }

    public function test_unresolvable_instances_throw_errors(): void {
        $manager = new MultipleInstanceManagerTestManager(new Container());

        self::assertThrows(
            \RuntimeException::class,
            () ==> $manager->instance('missing'),
        );
    }

    public function test_custom_driver_closure_bound_object_is_multiple_instance_manager(
    ): void {
        $manager = new MultipleInstanceManagerTestManager(new Container());
        $manager->extend('custom', ($_app, $_config) ==> $manager);
        self::assertSame($manager, $manager->instance('custom'));
    }
}

<<__EntryPoint>>
async function laravel_integration_support_multiple_instance_manager_test(
): Awaitable<void> {
    await (new MultipleInstanceManagerTest())->run();
}
