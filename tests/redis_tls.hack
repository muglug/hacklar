namespace Hacklar\Test;

use namespace HH\Lib\{Network, OS, SecureRandom, Str, TCP};
use namespace Hacklar;

<<__EntryPoint>>
async function verify_redis_tls(): Awaitable<void> {
    $url = \App\setting('TEST_REDIS_TLS_URL', '');
    $wrongHost = \App\setting('TEST_REDIS_TLS_WRONG_HOST_URL', '');
    $untrusted = \App\setting('TEST_REDIS_TLS_UNTRUSTED_URL', '');
    $plaintext = \App\setting('TEST_REDIS_TLS_PLAINTEXT_URL', '');
    invariant(
        $url !== '' &&
            $wrongHost !== '' &&
            $untrusted !== '' &&
            $plaintext !== '',
        'Configure verified, wrong-host, untrusted, and plaintext TLS fixture URLs',
    );
    $redis = \Illuminate\Redis\Connections\Connection::fromUrl(
        $url,
        0,
        'tls:'.SecureRandom\string(12).':',
    );
    $key = $redis->key('test', 'reply');
    $connection = await $redis->dedicated();
    try {
        $client = (await $connection->request(vec['CLIENT', 'INFO'])) as string;
        invariant(
            Str\contains($client, ' db=2 ') &&
                Str\contains($client, ' name=verified-tls '),
            'The verified transport completes AUTH, SELECT, and client naming',
        );
    } finally {
        $connection->close();
    }

    $binary = "TLS\0\xff\r\nRedis";
    try {
        invariant(
            await $redis->pipeline(
                vec[vec['SET', $key, $binary], vec['GET', $key]],
                true,
            ) ===
                vec['OK', $binary],
            'The TLS exchange preserves binary Redis replies and transactions',
        );
        $subscriber = await $redis->createSubscription(vec[$key]);
        try {
            $pending = $subscriber->next();
            invariant(
                await $redis->publish($key, $binary) === 1,
                'The TLS subscriber receives a publication',
            );
            invariant(
                await $pending ===
                    shape(
                        'channel' => $key,
                        'pattern' => null,
                        'payload' => $binary,
                    ),
                'Concurrent TLS sockets preserve the subscription frame',
            );
            $pending = $subscriber->next();
            $subscriber->close();
            invariant(
                (await $pending) is null,
                'Closing a TLS subscription wakes its pending read',
            );
        } finally {
            $subscriber->close();
        }
    } finally {
        await $redis->command(vec['DEL', $key]);
    }

    $connection = await $redis->dedicated();
    try {
        try {
            await $connection->request(vec['BLPOP', $key, '0'], 100000000);
            invariant_violation('Expected a TLS read timeout');
        } catch (OS\ErrnoException $error) {
            invariant(
                $error->getErrno() === OS\Errno::ETIMEDOUT,
                'TLS reads honor Redis response timeouts',
            );
        }
    } finally {
        $connection->close();
    }

    foreach (vec[$wrongHost, $untrusted, $plaintext] as $index => $endpoint) {
        try {
            await \Illuminate\Redis\Connections\Connection::fromUrl($endpoint)
                ->command(vec['PING']);
            invariant_violation('Invalid TLS endpoint was accepted');
        } catch (OS\ErrnoException $error) {
            $errno = $error->getErrno();
            invariant(
                $errno === OS\Errno::ECONNABORTED ||
                    ($index === 2 && $errno === OS\Errno::ETIMEDOUT),
                'Expected TLS rejection for fixture %d, got errno %d',
                $index,
                $errno,
            );
        }
    }
    await redis_tls_connect_timeout();
    echo
        "Verified Redis TLS authentication, subscriptions, and fail-closed checks passed\n";
}

async function redis_tls_connect_timeout(): Awaitable<void> {
    $listener = await TCP\Server::createAsync(
        Network\IPProtocolVersion::IPV4,
        '127.0.0.1',
        0,
    );
    try {
        list($_host, $port) = $listener->getLocalAddress();
        try {
            await \Illuminate\Redis\Connections\Connection::fromUrl(
                'rediss://127.0.0.1:'.(string)$port.'?connect_timeout=100ms',
            )->command(vec['PING']);
            invariant_violation(
                'Expected a timeout before a stalled TLS handshake',
            );
        } catch (OS\ErrnoException $error) {
            invariant(
                $error->getErrno() === OS\Errno::ETIMEDOUT,
                'The connect deadline bounds TLS negotiation',
            );
        }
    } finally {
        $listener->stopListening();
    }
}
