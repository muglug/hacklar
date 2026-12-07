namespace Hacklar\Test\Laravel\Cache;

use type Illuminate\Cache\Repository;

// Laravel's cache tests use ArrayStore. The cache here is database
// backed, so each test gets a fresh in-memory SQLite cache table. Pass a
// frozen clock where Laravel's test moves Carbon's test clock.
async function fresh_cache_repository(
    ?\Hacklar\Clock $clock = null,
): Awaitable<Repository> {
    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    await $db->execute(\Hacklar\Sql::raw(
        'CREATE TABLE lara_cache (id CHAR(64) PRIMARY KEY, contents TEXT NOT NULL, expires BIGINT NOT NULL)',
    ));
    return new Repository($db, 'lara_cache', vec[], $clock);
}
