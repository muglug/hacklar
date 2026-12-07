namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\{Str, Vec};
use type HackCompat\Http\Cookie;
use type Illuminate\Cookie\{CookieJar, CookieValuePrefix};
use type Illuminate\Cookie\Middleware\EncryptCookies;
use type Illuminate\Http\{Request, Response};

final class SerializedCookies extends EncryptCookies {
    public static function enableSerialization(): void {
        static::$serialize = true;
    }

    public function arrayValues(
        string $key,
        dict<string, string> $cookie,
    ): dict<arraykey, ?string> {
        $plain = dict[];
        foreach ($this->decryptArray($cookie) as $index => $value)
            $plain[$index] = (string)$value;
        return $this->validateArray($key, $plain);
    }

    public function replaced(string $cookie, string $value): string {
        return $this->duplicate($cookie, $value);
    }
}

<<__EntryPoint>>
async function cookies_test(): Awaitable<void> {
    $prefix = CookieValuePrefix::create('theme', 'fixture-key');
    invariant(
        $prefix === '39d9bdf5b71150784ac019293a18eb5587e7ddc5|' &&
            CookieValuePrefix::remove($prefix.'blue') === 'blue' &&
            CookieValuePrefix::remove('short') === '' &&
            CookieValuePrefix::validate(
                'theme',
                $prefix,
                vec['fixture-key'],
            ) ===
                '' &&
            CookieValuePrefix::validate('copy', $prefix, vec['fixture-key'])
                is null,
        'Laravel CookieValuePrefix creates, removes and validates the wire prefix',
    );
    $key = \Illuminate\Encryption\Encrypter::generateKey(
        Hacklar\Cipher::AES256CBC,
    );
    $old =
        new \Illuminate\Encryption\Encrypter($key, Hacklar\Cipher::AES256CBC);
    $crypt = (
        new \Illuminate\Encryption\Encrypter(
            \Illuminate\Encryption\Encrypter::generateKey(
                Hacklar\Cipher::AES256CBC,
            ),
            Hacklar\Cipher::AES256CBC,
        )
    )->previousKeys(vec[$key]);
    $middleware = new EncryptCookies($crypt);
    $middleware->disableFor('clear');
    $configured = (new \Illuminate\Foundation\Configuration\Middleware())
        ->encryptCookies(vec['global']);
    invariant(
        $configured->getGlobalMiddleware() === vec[] &&
            $middleware->isDisabled('global'),
        'Middleware configuration excludes cookies from encryption',
    );
    $token =
        $old->encryptString(CookieValuePrefix::create('theme', $key).'blue');
    $xsrf = $old->encryptString(
        CookieValuePrefix::create('XSRF-TOKEN', $key).'csrf-fixture',
    );
    $empty = $old->encryptString(CookieValuePrefix::create('empty', $key));
    $request = new Request(
        'GET',
        '/',
        '',
        dict['x-xsrf-token' => \rawurlencode($xsrf)],
        dict[
            'theme' => $token,
            'copied' => $token,
            'damaged' => 'invalid',
            'clear' => 'ok',
            'global' => 'plain',
            'empty' => $empty,
        ],
    );
    $response = await $middleware->handle($request, async $r ==> {
        invariant(
            $r->cookies ===
                dict[
                    'theme' => 'blue',
                    'clear' => 'ok',
                    'global' => 'plain',
                    'empty' => '',
                ],
            'Rotation, name binding, exclusions, empty values and tampering',
        );
        invariant(
            ($r->headers['x-xsrf-token'] ?? '') === 'csrf-fixture',
            'Encrypted XSRF-TOKEN echoed in a header',
        );
        $jar = new CookieJar();
        return (new Response(200, ''))
            ->cookie($jar->make('theme', 'black; blue', 1))
            ->withCookie($jar->make('clear', 'ok'))
            ->withCookies(vec[$jar->forget('removed', '/specific')]);
    });
    $line = $response->headers['Set-Cookie'] ?? '';
    $value = Str\strip_prefix(Str\split($line, ';')[0], 'theme=');
    $plaintext = $crypt->decryptString(\rawurldecode($value));
    invariant(
        CookieValuePrefix::validate(
            'theme',
            $plaintext,
            vec[$crypt->getKey()],
        ) ===
            'black; blue' &&
            Str\contains($line, 'Max-Age=60'),
        'Cookie ciphertext and attributes',
    );
    invariant(
        Str\starts_with($response->additionalCookies[0], 'clear=ok;') &&
            Str\contains($response->additionalCookies[1], 'Max-Age=0'),
        'Multiple cookies and expiry',
    );
    EncryptCookies::flushState();
    invariant(
        $middleware->isDisabled('clear') && !$middleware->isDisabled('global'),
        'Flushing global exclusions preserves the instance exclusions',
    );

    $arrays = new SerializedCookies($old);
    $parts = $arrays->arrayValues('prefs', dict[
        'a' => $old->encryptString(
            CookieValuePrefix::create('prefs[a]', $key).'dark',
        ),
        'b' => $old->encryptString(
            CookieValuePrefix::create('prefs[a]', $key).'moved',
        ),
    ]);
    invariant(
        $parts === dict['a' => 'dark', 'b' => null] &&
            $arrays->replaced('theme=old; Path=/; HttpOnly', 'a b') ===
                'theme=a%20b; Path=/; HttpOnly',
        'Array cookie values bind to their indexed names and duplicates keep attributes',
    );
    SerializedCookies::enableSerialization();
    $legacy = new SerializedCookies($crypt);
    $legacyToken =
        $old->encrypt(CookieValuePrefix::create('theme', $key).'legacy');
    $legacyResponse = await $legacy->handle(
        new Request('GET', '/', '', dict[], dict[
            'theme' => $legacyToken,
            'invalid-type' => $old->encrypt(123),
        ]),
        async $r ==> {
            invariant(
                $r->cookies === dict['theme' => 'legacy'],
                'Configured serialized cookie values are read as strings',
            );
            return (new Response(200, ''))
                ->cookie((new CookieJar())->make('theme', 'serialized'));
        },
    );
    $line = $legacyResponse->headers['Set-Cookie'] ?? '';
    $value = Str\strip_prefix(Str\split($line, ';')[0], 'theme=');
    $plaintext = $crypt->decrypt(\rawurldecode($value));
    invariant(
        $plaintext is string &&
            CookieValuePrefix::validate(
                'theme',
                $plaintext,
                vec[$crypt->getKey()],
            ) ===
                'serialized',
        'Configured serialized cookie values are written for Laravel compatibility',
    );
    SerializedCookies::flushState();
    invariant(
        !SerializedCookies::serialized('theme'),
        'Flush resets the serialization flag',
    );
    await queued_cookies();
}

async function queued_cookies(): Awaitable<void> {
    $jar = new CookieJar();
    $jar->queue($jar->make('theme', 'dark'));
    $jar->queue($jar->make('theme', 'light', 0, '/admin'));
    $jar->setDefaultPathAndDomain(
        '/app',
        'example.test',
        true,
        Cookie::SAMESITE_STRICT,
    )
        ->queue($jar->make('lang', 'en'));
    $jar->expire('old', '/app', 'example.test');
    $line = (?Cookie $cookie) ==> $cookie?->__toString();
    invariant(
        $line($jar->queued('theme')) ===
            'theme=light; Path=/admin; Secure; HttpOnly; SameSite=Lax' &&
            $line($jar->queued('theme', null, '/')) ===
                'theme=dark; Path=/; Secure; HttpOnly; SameSite=Lax' &&
            $jar->queued('missing', () ==> 'fallback') === 'fallback' &&
            $jar->queued('theme', () ==> 'none', '/other') === 'none' &&
            $line($jar->queued('lang')) ===
                'lang=en; Path=/app; Domain=example.test; Secure; HttpOnly; SameSite=Strict' &&
            Str\contains($line($jar->queued('old')) ?? '', 'Max-Age=0') &&
            $jar->hasQueued('theme', '/admin') &&
            !$jar->hasQueued('theme', '/other'),
        'Queued cookies are kept by name and path with the jar defaults',
    );
    $jar->unqueue('theme', '/admin');
    $jar->unqueue('old');
    $jar->unqueue('missing', '/');
    invariant(
        Vec\map($jar->getQueuedCookies(), $c ==> $c->__toString()) ===
            vec[
                'theme=dark; Path=/; Secure; HttpOnly; SameSite=Lax',
                'lang=en; Path=/app; Domain=example.test; Secure; HttpOnly; SameSite=Strict',
            ] &&
            Str\contains(
                $jar->forever('remember', 'yes', '/')->__toString(),
                'Max-Age=34560000',
            ),
        'Unqueued cookies are dropped',
    );
    $middleware =
        new \Illuminate\Cookie\Middleware\AddQueuedCookiesToResponse($jar);
    $response = await $middleware->handle(
        new Request('GET', '/'),
        async $_ ==> new Response(200, 'ok'),
    );
    $jar->unqueue('theme');
    invariant(
        Str\contains($response->headers['Set-Cookie'] ?? '', 'theme=dark') &&
            $jar->flushQueuedCookies()->getQueuedCookies() === vec[],
        'Queued cookies are added to responses',
    );
}
