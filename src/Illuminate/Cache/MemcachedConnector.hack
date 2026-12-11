namespace Illuminate\Cache;

// One entry of a memcached store's servers.
type MemcachedServer = shape(
    'host' => string,
    'port' => int,
    ?'weight' => int,
);

/**
 * Laravel's MemcachedConnector: a Memcached connection over the store's
 * servers, with its options and an optional persistent connection id.
 * Options are memcached option constants to values; HHVM's extension has
 * no setOptions(), so each is set in turn. HHVM's extension has no SASL
 * support (setSaslAuthData()), so credentials are rejected.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's connector is extensible. */
class MemcachedConnector {
    // Create a new Memcached connection.
    public function connect(
        vec<MemcachedServer> $servers,
        ?string $connectionId = null,
        dict<int, mixed> $options = dict[],
        vec<string> $credentials = vec[],
    ): \Memcached {
        $memcached = $this->getMemcached($connectionId, $credentials, $options);
        $list = $memcached->getServerList();
        if (!($list is Container<_>) || \HH\Lib\C\is_empty($list)) {
            // For each server in the array, we'll just extract the
            // configuration and add the server to the Memcached connection.
            foreach ($servers as $server)
                $memcached->addServer(
                    $server['host'],
                    $server['port'],
                    $server['weight'] ?? 0,
                );
        }
        return $memcached;
    }

    // Get a new Memcached instance.
    protected function getMemcached(
        ?string $connectionId,
        vec<string> $credentials,
        dict<int, mixed> $options,
    ): \Memcached {
        $memcached = $this->createMemcachedInstance($connectionId);
        if (\HH\Lib\C\count($credentials) === 2)
            $this->setCredentials($memcached, $credentials);
        foreach ($options as $option => $value)
            $memcached->setOption($option, $value);
        return $memcached;
    }

    // Create the Memcached instance.
    protected function createMemcachedInstance(
        ?string $connectionId,
    ): \Memcached {
        return $connectionId is null || $connectionId === ''
            ? new \Memcached()
            : new \Memcached($connectionId);
    }

    // Set the SASL credentials on the Memcached connection.
    protected function setCredentials(
        \Memcached $memcached,
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        vec<string> $credentials,
    ): void {
        $memcached->setOption(\Memcached::OPT_BINARY_PROTOCOL, true);
        throw new \InvalidArgumentException(
            'HHVM\'s memcached extension does not support SASL credentials.',
        );
    }
}
