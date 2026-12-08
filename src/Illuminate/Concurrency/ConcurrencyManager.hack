namespace Illuminate\Concurrency;

use type Illuminate\Contracts\Concurrency\Driver;
use type Illuminate\Support\{InstanceConfig, MultipleInstanceManager};

/**
 * Laravel's ConcurrencyManager.
 *
 * Only the sync driver is built in. Laravel's process driver serializes
 * closures and runs them in child artisan processes, and its fork driver
 * needs spatie/fork; Hack closures cannot be serialized and neither
 * package exists here, so both throw. Because of that the default
 * instance is "sync" rather than Laravel's "process". driver() takes a
 * string; Laravel's enum_value() unwrapping is not needed.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's manager is extensible. */
class ConcurrencyManager extends MultipleInstanceManager<Driver> {
    public function driver(?string $name = null): Driver {
        return $this->instance($name);
    }

    public function createSyncDriver(): SyncDriver {
        return new SyncDriver();
    }

    public function createProcessDriver(): Driver {
        throw new \RuntimeException(
            'The [process] concurrency driver is not available; closures cannot be serialized in Hack.',
        );
    }

    public function createForkDriver(): Driver {
        throw new \RuntimeException(
            'The [fork] concurrency driver is not available; it needs the spatie/fork package.',
        );
    }

    <<__Override>>
    protected function createNamedInstance(
        string $driver,
        InstanceConfig $config,
    ): Driver {
        if ($driver === 'sync') return $this->createSyncDriver();
        if ($driver === 'process') return $this->createProcessDriver();
        if ($driver === 'fork') return $this->createForkDriver();
        return parent::createNamedInstance($driver, $config);
    }

    <<__Override>>
    public function getDefaultInstance(): string {
        $default = $this->config->get('concurrency.default') ??
            $this->config->get('concurrency.driver');
        return $default is string ? $default : 'sync';
    }

    <<__Override>>
    public function setDefaultInstance(string $name): void {
        $this->config->set('concurrency.default', $name);
        $this->config->set('concurrency.driver', $name);
    }

    <<__Override>>
    public function getInstanceConfig(string $name): InstanceConfig {
        $config = $this->config->get('concurrency.driver.'.$name);
        return $config is KeyedContainer<_, _>
            ? dict(\HH\Lib\Dict\map_keys($config, $k ==> (string)$k))
            : dict['driver' => $name];
    }
}
