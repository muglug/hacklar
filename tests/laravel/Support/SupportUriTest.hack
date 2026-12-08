namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Contracts\Routing\{
    UrlControllerAction,
    UrlGenerator,
    UrlQuery,
};
use type Illuminate\Http\Request;
use type Illuminate\Routing\{Router, SignedUrlExpiration};
use type Illuminate\Support\{Stringable, Uri, UriQueryString};

/**
 * Port of laravel/framework tests/Support/SupportUriTest.php; the shared
 * InteractsWithData assertions, and what they leave out, are in
 * Concerns\TestsInteractsWithDataContract.
 *
 * Left out: test_macroable — Uri is not Macroable, as Hack has no magic
 * methods.
 *
 * Within ported tests: query arrays are dicts, with lists as vecs, and
 * pathSegments()->toArray() is a dict, as Collection::toArray() always
 * is; (string) casts are toString() or value(); named arguments are
 * positional. CustomUrlGeneratorResolver implements this port's
 * UrlGenerator contract, which takes a Request and a Router, and the
 * resolver returns it with a Router; temporarySignedRoute's '' expiration
 * is 0, as expirations are typed.
 */
final class SupportUriTest extends TestCase {
    use Concerns\TestsInteractsWithDataContract;

    // Added: Conditionable, Tappable and Responsable, which upstream does
    // not test directly.
    public function test_when_unless_tap_and_to_response(): void {
        $uri = Uri::of('https://laravel.com');

        self::assertSame(
            'https://laravel.com/docs',
            $uri->when(true, ($u, $_) ==> $u->withPath('docs'))->value(),
        );
        self::assertSame(
            'https://laravel.com',
            $uri->when(false, ($u, $_) ==> $u->withPath('docs'))->value(),
        );
        self::assertSame(
            'https://laravel.com/api',
            $uri->unless(
                true,
                ($u, $_) ==> $u->withPath('docs'),
                ($u, $_) ==> $u->withPath('api'),
            )
                ->value(),
        );
        self::assertSame($uri, $uri->when(true, ($_, $_) ==> null));

        $seen = new \HH\Lib\Ref('');
        self::assertSame(
            $uri,
            $uri->tap($u ==> {
                $seen->value = $u->value();
            }),
        );
        self::assertSame('https://laravel.com', $seen->value);

        $response = $uri->toResponse(Request::create('/'));
        self::assertTrue($response is \Illuminate\Http\RedirectResponse);
        self::assertSame(
            'https://laravel.com',
            ($response as \Illuminate\Http\RedirectResponse)->getTargetUrl(),
        );
    }

    public function test_can_build_special_urls(): void {
        Uri::setUrlGeneratorResolver(
            () ==> tuple(new CustomUrlGeneratorResolver(), new Router()),
        );

        self::assertSame('https://laravel.com/to', Uri::to('')->value());
        self::assertSame('https://laravel.com/route', Uri::route('')->value());
        self::assertSame(
            'https://laravel.com/signed-route',
            Uri::signedRoute('')->value(),
        );
        self::assertSame(
            'https://laravel.com/signed-route',
            Uri::temporarySignedRoute('', 0)->value(),
        );
        self::assertSame(
            'https://laravel.com/action',
            Uri::action('')->value(),
        );
    }

    public function test_basic_uri_interactions(): void {
        $originalUri = 'https://laravel.com/docs/installation';
        $uri = Uri::of($originalUri);

        self::assertSame('https://laravel.com', $uri->origin());
        self::assertSame('https', $uri->scheme());
        self::assertNull($uri->user());
        self::assertNull($uri->password());
        self::assertSame('laravel.com', $uri->host());
        self::assertNull($uri->port());
        self::assertSame('docs/installation', $uri->path());
        self::assertSame(dict[], $uri->query()->toArray());
        self::assertSame('', $uri->query()->value());
        self::assertSame('', $uri->query()->decode());
        self::assertNull($uri->fragment());
        self::assertEquals($originalUri, $uri->toString());

        $uri = Uri::of(
            'https://taylor:password@laravel.com/docs/installation?version=1#hello',
        );

        self::assertSame('https://laravel.com', $uri->origin());
        self::assertSame('taylor', $uri->user());
        self::assertSame('password', $uri->password());
        self::assertSame('hello', $uri->fragment());
        self::assertEquals(dict['version' => 1], $uri->query()->all());
        self::assertEquals(1, $uri->query()->integer('version'));
        self::assertSame('taylor:password@laravel.com', $uri->authority());
    }

    public function test_is_empty_and_is_not_empty(): void {
        self::assertTrue(Uri::of('')->isEmpty());
        self::assertFalse(Uri::of('')->isNotEmpty());

        self::assertFalse(Uri::of('https://laravel.com')->isEmpty());
        self::assertTrue(Uri::of('https://laravel.com')->isNotEmpty());
    }

    public function test_origin(): void {
        self::assertSame(
            'https://github.com:80',
            Uri::of('https://github.com:80/a/b#x')->origin(),
        );
        self::assertSame(
            'https://a.com',
            Uri::of('https://A.com:443/x')->origin(),
        );
        self::assertSame('http://a.com', Uri::of('http://a.com:80')->origin());
        self::assertSame(
            'wss://a.com:8080',
            Uri::of('wss://a.com:8080/socket')->origin(),
        );

        self::assertNull(Uri::of('/rel')->origin());
        self::assertNull(Uri::of('mailto:x@y.z')->origin());
        self::assertNull(Uri::of('file:///etc/hosts')->origin());
        self::assertNull(Uri::of('')->origin());
    }

    public function test_without_fragment(): void {
        $uri = Uri::of('https://laravel.com/docs/installation#introduction');

        self::assertSame('introduction', $uri->fragment());

        $withoutFragment = $uri->withoutFragment();

        self::assertNull($withoutFragment->fragment());
        self::assertSame(
            'https://laravel.com/docs/installation',
            $withoutFragment->value(),
        );

        // Original URI should be unchanged (immutability).
        self::assertSame('introduction', $uri->fragment());
    }

    public function test_without_fragment_on_uri_without_fragment(): void {
        $uri = Uri::of('https://laravel.com/docs');

        $withoutFragment = $uri->withoutFragment();

        self::assertNull($withoutFragment->fragment());
        self::assertSame('https://laravel.com/docs', $withoutFragment->value());
    }

    public function test_complicated_query_string_parsing(): void {
        $uri = Uri::of(
            'https://example.com/users?key_1=value&key_2[sub_field]=value&key_3[]=value&key_4[9]=value&key_5[][][foo][9]=bar&key.6=value&flag_value',
        );

        self::assertEquals(
            dict[
                'key_1' => 'value',
                'key_2' => dict[
                    'sub_field' => 'value',
                ],
                'key_3' => vec[
                    'value',
                ],
                'key_4' => dict[
                    9 => 'value',
                ],
                'key_5' => vec[
                    vec[
                        dict[
                            'foo' => dict[
                                9 => 'bar',
                            ],
                        ],
                    ],
                ],
                'key.6' => 'value',
                'flag_value' => '',
            ],
            $uri->query()->all(),
        );

        self::assertSame(
            'key_1=value&key_2[sub_field]=value&key_3[]=value&key_4[9]=value&key_5[][][foo][9]=bar&key.6=value&flag_value',
            $uri->query()->decode(),
        );
    }

    public function test_uri_building(): void {
        $uri = Uri::of();

        $uri = $uri->withHost('laravel.com')
            ->withScheme('https')
            ->withUser('taylor', 'password')
            ->withPath('/docs/installation')
            ->withPort(80)
            ->withQuery(dict['version' => 1])
            ->withFragment('hello');

        $expected =
            'https://taylor:password@laravel.com:80/docs/installation?version=1#hello';

        self::assertEquals($expected, $uri->__toString());
        self::assertEquals($expected, $uri->value());
        self::assertEquals($expected, $uri->toString());
    }

    public function test_to_stringable(): void {
        $uri = Uri::of('https://laravel.com/docs/installation?version=1#hello');

        $stringable = $uri->toStringable();

        self::assertInstanceOf(Stringable::class, $stringable);
        self::assertSame(
            'https://laravel.com/docs/installation?version=1#hello',
            $stringable->toString(),
        );
        self::assertSame($uri->value(), $stringable->toString());
    }

    public function test_complicated_query_string_manipulation(): void {
        $uri = Uri::of('https://laravel.com');

        $uri = $uri->withQuery(dict[
            'name' => 'Taylor',
            'age' => 38,
            'role' => dict[
                'title' => 'Developer',
                'focus' => 'PHP',
            ],
            'tags' => vec[
                'person',
                'employee',
            ],
            'flag' => '',
        ])
            ->withoutQuery(vec['name']);

        self::assertSame(
            'age=38&role[title]=Developer&role[focus]=PHP&tags[0]=person&tags[1]=employee&flag=',
            $uri->query()->decode(),
        );
        self::assertSame(
            'name=Taylor',
            $uri->replaceQuery(dict['name' => 'Taylor'])->query()->decode(),
        );

        // Push onto multi-value and missing items...
        $uri = Uri::of('https://laravel.com?tags[]=foo');

        self::assertEquals(
            dict['tags' => vec['foo', 'bar']],
            $uri->pushOntoQuery('tags', 'bar')->query()->all(),
        );
        self::assertEquals(
            dict['tags' => vec['foo', 'bar', 'baz']],
            $uri->pushOntoQuery('tags', vec['bar', 'baz'])->query()->all(),
        );
        self::assertEquals(
            dict['tags' => vec['foo'], 'names' => vec['Taylor']],
            $uri->pushOntoQuery('names', 'Taylor')->query()->all(),
        );

        // Push onto single value item...
        $uri = Uri::of('https://laravel.com?tag=foo');

        self::assertEquals(
            dict['tag' => vec['foo', 'bar']],
            $uri->pushOntoQuery('tag', 'bar')->query()->all(),
        );
    }

    public function test_query_strings_with_dots_can_be_replaced_or_merged_consistently(
    ): void {
        $uri = Uri::of('https://dot.test/?foo.bar=baz');

        self::assertSame(
            'foo.bar=baz&foo[bar]=zab',
            $uri->withQuery(dict['foo.bar' => 'zab'])->query()->decode(),
        );
        self::assertSame(
            'foo[bar]=zab',
            $uri->replaceQuery(dict['foo.bar' => 'zab'])->query()->decode(),
        );
    }

    public function test_query_strings_with_asterisks_are_treated_as_literal_keys(
    ): void {
        $uri = Uri::of('https://laravel.com/?role=user&tenant=10');

        self::assertEquals(
            dict['role' => 'user', 'tenant' => '10', '*' => 'admin'],
            $uri->withQuery(dict['*' => 'admin'])->query()->all(),
        );

        $uri = Uri::of('https://laravel.com/');

        self::assertEquals(
            dict['*' => 'admin'],
            $uri->withQuery(dict['*' => 'admin'])->query()->all(),
        );

        $uri = Uri::of(
            'https://laravel.com/?filter[name]=taylor&filter[role]=user',
        );

        self::assertEquals(
            dict[
                'filter' => dict[
                    'name' => 'taylor',
                    'role' => 'user',
                    '*' => 'masked',
                ],
            ],
            $uri->withQuery(dict['filter.*' => 'masked'])->query()->all(),
        );

        $uri = Uri::of('https://laravel.com/?role=user');

        self::assertEquals(
            dict['*' => 'admin'],
            $uri->withQuery(dict['*' => 'admin'], false)->query()->all(),
        );
    }

    public function test_with_query_if_missing_treats_asterisks_as_literal_keys(
    ): void {
        $uri = Uri::of('https://laravel.com/?role=user&tenant=10');

        self::assertEquals(
            dict['role' => 'user', 'tenant' => '10', '*' => 'admin'],
            $uri->withQueryIfMissing(dict['*' => 'admin'])->query()->all(),
        );
    }

    public function test_decoding_the_entire_uri(): void {
        $uri = Uri::of('https://laravel.com/docs/11.x/installation')
            ->withQuery(dict['tags' => vec['first', 'second']]);

        self::assertSame(
            'https://laravel.com/docs/11.x/installation?tags[0]=first&tags[1]=second',
            $uri->decode(),
        );
    }

    public function test_decoding_the_entire_uri_preserves_the_fragment(
    ): void {
        $uri = Uri::of(
            'https://laravel.com/docs/11.x/routing?q=laravel%20docs#route-model-binding',
        );

        self::assertSame(
            'https://laravel.com/docs/11.x/routing?q=laravel docs#route-model-binding',
            $uri->decode(),
        );
    }

    public function test_with_query_if_missing(): void {
        // Test adding new parameters while preserving existing ones
        $uri = Uri::of('https://laravel.com?existing=value');

        $uri = $uri->withQueryIfMissing(dict[
            'new' => 'parameter',
            'existing' => 'new_value',
        ]);

        self::assertSame(
            'existing=value&new=parameter',
            $uri->query()->decode(),
        );

        // Test adding complex nested arrays to empty query string
        $uri = Uri::of('https://laravel.com');

        $uri = $uri->withQueryIfMissing(dict[
            'name' => 'Taylor',
            'role' => dict[
                'title' => 'Developer',
                'focus' => 'PHP',
            ],
            'tags' => vec[
                'person',
                'employee',
            ],
        ]);

        self::assertSame(
            'name=Taylor&role[title]=Developer&role[focus]=PHP&tags[0]=person&tags[1]=employee',
            $uri->query()->decode(),
        );

        // Test partial array merging and preserving indexed arrays
        $uri = Uri::of('https://laravel.com?name=Taylor&tags[0]=person');

        $uri = $uri->withQueryIfMissing(dict[
            'name' => 'Changed',
            'age' => 38,
            'tags' => vec['should', 'not', 'change'],
        ]);

        self::assertSame(
            'name=Taylor&tags[0]=person&age=38',
            $uri->query()->decode(),
        );
        self::assertEquals(
            dict[
                'name' => 'Taylor',
                'tags' => vec['person'],
                'age' => 38,
            ],
            $uri->query()->all(),
        );

        $uri = Uri::of('https://laravel.com?user[name]=Taylor');

        $uri = $uri->withQueryIfMissing(dict[
            'user' => dict[
                'name' => 'Should Not Change',
                'age' => 38,
            ],
            'settings' => dict[
                'theme' => 'dark',
            ],
        ]);
        self::assertEquals(
            dict[
                'user' => dict[
                    'name' => 'Taylor',
                ],
                'settings' => dict[
                    'theme' => 'dark',
                ],
            ],
            $uri->query()->all(),
        );
    }

    public function test_with_query_prevents_empty_query_string(): void {
        $uri = Uri::of('https://laravel.com');

        self::assertSame('https://laravel.com', $uri->toString());
        self::assertSame(
            'https://laravel.com',
            $uri->withQuery(dict[])->toString(),
        );
    }

    public function test_path_segments(): void {
        $uri = Uri::of('https://laravel.com');

        self::assertSame(dict[], $uri->pathSegments()->toArray());

        $uri = Uri::of('https://laravel.com/one/two/three');

        self::assertEquals(
            dict[0 => 'one', 1 => 'two', 2 => 'three'],
            $uri->pathSegments()->toArray(),
        );
        self::assertSame('one', $uri->pathSegments()->first());

        $uri = Uri::of('https://laravel.com/one/two/three?foo=bar');

        self::assertCount(3, $uri->pathSegments());

        $uri = Uri::of('https://laravel.com/one/two/three/?foo=bar');

        self::assertCount(3, $uri->pathSegments());

        $uri = Uri::of('https://laravel.com/one/two/three/#foo=bar');

        self::assertCount(3, $uri->pathSegments());
    }

    public function test_exists_method(): void {
        $this->assertDataExistsContract();
        $this->assertDataExistsNestedContract();
    }

    public function test_has_method(): void {
        $this->assertDataHasContract();
        $this->assertDataHasNestedContract();
    }

    public function test_has_any_method(): void {
        $this->assertDataHasAnyContract();
        $this->assertDataHasAnyNestedContract();
    }

    public function test_when_has_method(): void {
        $this->assertDataWhenHasContract();
        $this->assertDataWhenHasNestedContract();
    }

    public function test_filled_method(): void {
        $this->assertDataFilledContract();
        $this->assertDataFilledNestedContract();
    }

    public function test_is_not_filled_method(): void {
        $this->assertDataIsNotFilledContract();
        $this->assertDataIsNotFilledNestedContract();
    }

    public function test_any_filled_method(): void {
        $this->assertDataAnyFilledContract();
        $this->assertDataAnyFilledNestedContract();
    }

    public function test_when_filled_method(): void {
        $this->assertDataWhenFilledContract();
        $this->assertDataWhenFilledNestedContract();
    }

    public function test_when_enum_method(): void {
        $this->assertDataWhenEnumContract();
    }

    public function test_missing_method(): void {
        $this->assertDataMissingContract();
        $this->assertDataMissingNestedContract();
    }

    public function test_when_missing_method(): void {
        $this->assertDataWhenMissingContract();
        $this->assertDataWhenMissingNestedContract();
    }

    public function test_str_method(): void {
        $this->assertDataStrContract();
    }

    public function test_string_method(): void {
        $this->assertDataStringContract();
        $this->assertDataStringStrictContract();
    }

    public function test_boolean_method(): void {
        $this->assertDataBooleanContract();
        $this->assertDataBooleanStrictContract();
    }

    public function test_integer_method(): void {
        $this->assertDataIntegerContract();
        $this->assertDataIntegerStrictContract();
    }

    public function test_float_method(): void {
        $this->assertDataFloatContract();
        $this->assertDataFloatStrictContract();
    }

    public function test_clamp_method(): void {
        $this->assertDataClampContract();
    }

    public function test_date_method(): void {
        $this->assertDataDateContract();
    }

    public function test_interval_method(): void {
        $this->assertDataIntervalContract();
    }

    public function test_uuid_method(): void {
        $this->assertDataUuidContract();
    }

    public function test_ulid_method(): void {
        $this->assertDataUlidContract();
    }

    public function test_enum_method(): void {
        $this->assertDataEnumContract();
        $this->assertDataEnumNestedContract();
    }

    public function test_enums_method(): void {
        $this->assertDataEnumsContract();
    }

    public function test_array_method(): void {
        $this->assertDataArrayContract();
    }

    public function test_collect_method(): void {
        $this->assertDataCollectContract();
        $this->assertDataCollectNestedContract();
    }

    public function test_only_method(): void {
        $this->assertDataOnlyContract();
        $this->assertDataOnlyNestedContract();
    }

    public function test_except_method(): void {
        $this->assertDataExceptContract();
        $this->assertDataExceptNestedContract();
    }

    <<DataProvider('authorityBackslashProvider')>>
    public function test_backslashes_delimiting_the_authority_are_parsed_like_browsers(
        string $uri,
        string $host,
        string $value,
    ): void {
        $parsed = Uri::of($uri);

        self::assertSame($host, $parsed->host());
        self::assertSame($value, $parsed->value());
    }

    public function authorityBackslashProvider(): vec<vec<string>> {
        return vec[
            // backslash before userinfo delimiter
            vec[
                'https://evil.com\@laravel.com',
                'evil.com',
                'https://evil.com/@laravel.com',
            ],
            // uppercase scheme
            vec[
                'HTTPS://evil.com\@laravel.com',
                'evil.com',
                'https://evil.com/@laravel.com',
            ],
            // backslash after host
            vec[
                'https://laravel.com\docs',
                'laravel.com',
                'https://laravel.com/docs',
            ],
            // backslash after port
            vec[
                'https://laravel.com:8080\@evil.com',
                'laravel.com',
                'https://laravel.com:8080/@evil.com',
            ],
            // backslashes after scheme
            vec['https:\\\\evil.com', 'evil.com', 'https://evil.com'],
            // single backslash after scheme
            vec['https:\evil.com', 'evil.com', 'https://evil.com'],
            // mixed slashes after scheme
            vec['http:/\evil.com/docs', 'evil.com', 'http://evil.com/docs'],
            // websocket scheme
            vec[
                'wss://evil.com\@laravel.com',
                'evil.com',
                'wss://evil.com/@laravel.com',
            ],
            // ftp scheme
            vec[
                'ftp://evil.com\@laravel.com',
                'evil.com',
                'ftp://evil.com/@laravel.com',
            ],
        ];
    }

    public function test_backslashes_outside_the_authority_are_not_normalized(
    ): void {
        self::assertSame(
            'https://laravel.com/a%5Cb?x=%5C#%5C',
            Uri::of('https://laravel.com/a\b?x=\#\\')->value(),
        );
        self::assertSame(
            'laravel.com',
            Uri::of('https://laravel.com?x=\@evil.com')->host(),
        );
        self::assertSame(
            'laravel.com',
            Uri::of('https://laravel.com#\@evil.com')->host(),
        );
    }

    public function test_backslashes_in_non_special_scheme_authority_are_not_normalized(
    ): void {
        $uri = Uri::of('foo://evil.com\@laravel.com');

        self::assertSame('laravel.com', $uri->host());
        self::assertSame('foo://evil.com%5C@laravel.com', $uri->value());
    }

    <<__Override>>
    protected static function arrayToDataFactory(
        dict<arraykey, mixed> $data,
    ): UriQueryString {
        return Uri::of('https://laravel.com')->withQuery($data)->query();
    }
}

final class CustomUrlGeneratorResolver implements UrlGenerator {
    public function current(Request $_request): string {
        return 'https://laravel.com/current';
    }

    public static function previous(
        Request $_request,
        ?string $_fallback = null,
    ): string {
        return 'https://laravel.com/previous';
    }

    public function to(
        string $_path,
        vec<string> $_extra = vec[],
        ?bool $_secure = null,
    ): string {
        return 'https://laravel.com/to';
    }

    public function secure(
        string $_path,
        vec<string> $_parameters = vec[],
    ): string {
        return 'https://laravel.com/secure';
    }

    public function asset(string $_path, ?bool $_secure = null): string {
        return 'https://laravel.com/asset';
    }

    public function query(
        string $_path,
        UrlQuery $_query = dict[],
        vec<string> $_extra = vec[],
        ?bool $_secure = null,
    ): string {
        return 'https://laravel.com/query';
    }

    public function route(
        Router $_router,
        string $_name,
        dict<string, string> $_parameters = dict[],
        bool $_absolute = true,
    ): string {
        return 'https://laravel.com/route';
    }

    public function signedRoute(
        Router $_router,
        string $_name,
        dict<string, string> $_parameters = dict[],
        ?SignedUrlExpiration $_expiration = null,
        bool $_absolute = true,
        dict<string, string> $_query = dict[],
    ): string {
        return 'https://laravel.com/signed-route';
    }

    public function temporarySignedRoute(
        Router $_router,
        string $_name,
        SignedUrlExpiration $_expiration,
        dict<string, string> $_parameters = dict[],
        bool $_absolute = true,
    ): string {
        return 'https://laravel.com/temporary-signed-route';
    }

    public function action(
        Router $_router,
        UrlControllerAction $_action,
        dict<string, string> $_parameters = dict[],
        bool $_absolute = true,
    ): string {
        return 'https://laravel.com/action';
    }

    public function getRootControllerNamespace(): string {
        return 'App\\Http\\Controllers';
    }

    public function setRootControllerNamespace(string $_rootNamespace): this {
        return $this;
    }
}

<<__EntryPoint>>
async function laravel_support_uri_test(): Awaitable<void> {
    await (new SupportUriTest())->run();
}
