namespace Hacklar\Test\Laravel\Http;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Http\{Request, Response, UploadedFile};
use type Illuminate\Routing\Route;
use type Illuminate\Session\{NullSessionHandler, Store};

/**
 * Port of laravel/framework tests/Http/HttpRequestTest.php; the shared
 * data assertions, and what they leave out, are in
 * Support\Concerns\TestsInteractsWithDataContract, whose factory is
 * Request::create('/', 'GET', $data) in place of new Request($data).
 *
 * Hack differences:
 * - Hack objects have no array access: $request['x'] is
 *   $request->offsetGet('x') and isset($request['x']) is
 *   $request->offsetExists('x').
 * - Laravel's magic $request->foo is input('foo'), and isset($request->foo)
 *   is input('foo') !== null. Where __get falls back to route parameters
 *   or reads uploaded files (testMagicMethods' route cases and
 *   testMagicMethodsMergeNestedInputAndFilesWhilePreferringInput), the
 *   port reads offsetGet, which has __get's semantics.
 * - Header, server and parameter bags are not ported: $request->headers
 *   is a dict of lowercase names, so $request->headers->set('X-Foo', 'v')
 *   is $request->headers['x-foo'] = 'v' and setting null unsets it;
 *   $request->server->set('HTTP_X_MOZ', ...) sets the x-moz header the
 *   server key derives from; $request->query->all() and
 *   $request->request->all() are the query and form dicts.
 * - header() and cookie() take a key and return a string, as their values
 *   are typed strings; header(null) and cookie() / cookie(null) are the
 *   headers and cookies dicts (a header is one string, not a list of
 *   values). json() takes no key and returns the decoded dict (Laravel's
 *   InputBag::all()), so json('name', $default) reads that dict.
 * - route() takes no parameter name: $request->route('x', $default) is
 *   $request->route()?->parameter('x', $default). Routes are built from a
 *   method list, URI and handler, and are bound with explicit parameters
 *   rather than by matching the request path.
 * - Uploaded files are real UploadedFile instances in place of PHPUnit
 *   mocks and Symfony's UploadedFile.
 * - Query strings parse into dicts, so user[]=a&user[]=b reads as
 *   dict[0 => 'a', 1 => 'b']; a top-level JSON 0 decodes to dict[0 => 0].
 * - getSession() returns the Store itself rather than Symfony's session
 *   decorator, and throws Symfony's message as an UnexpectedValueException
 *   (Symfony's SessionNotFoundException is one).
 *
 * - createFromBase() takes a Request, as there is no Symfony request; the
 *   Symfony base requests are built with Request::create(). A JSON
 *   request's body parameters (post(), get(), Symfony's request bag) are
 *   its decoded body, so $request->request->all() is post().
 *
 * Added for this port: testSymfonyAccessors covers the Symfony request
 * methods Laravel's Request facade documents (Symfony's own tests cover
 * them upstream).
 *
 * Left out:
 * - testOldMethodCanGetDefaultValueFromModelByKey: old() takes a plain
 *   default, not a model to read the key from.
 * - testGeneratingJsonRequestFromParentRequestUsesCorrectType: Symfony's
 *   getPayload() and InputBag are not ported.
 * - The json_last_error() assertion of
 *   testItDoesNotGenerateJsonErrorsForEmptyContent: Hack has no
 *   json_last_error(); the empty result is checked instead.
 */
final class HttpRequestTest extends TestCase {
    use \Hacklar\Test\Laravel\Support\Concerns\TestsInteractsWithDataContract;

    public function testInstanceMethod(): void {
        $request = Request::create('');
        self::assertSame($request, $request->instance());
    }

    public function testMethodMethod(): void {
        $request = Request::create('', 'GET');
        self::assertSame('GET', $request->method());

        $request = Request::create('', 'HEAD');
        self::assertSame('HEAD', $request->method());

        $request = Request::create('', 'POST');
        self::assertSame('POST', $request->method());

        $request = Request::create('', 'PUT');
        self::assertSame('PUT', $request->method());

        $request = Request::create('', 'PATCH');
        self::assertSame('PATCH', $request->method());

        $request = Request::create('', 'DELETE');
        self::assertSame('DELETE', $request->method());

        $request = Request::create('', 'OPTIONS');
        self::assertSame('OPTIONS', $request->method());
    }

    public function testRootMethod(): void {
        $request =
            Request::create('http://example.com/foo/bar/script.php?test');
        self::assertSame('http://example.com', $request->root());
    }

    public function testPathMethod(): void {
        $request = Request::create('');
        self::assertSame('/', $request->path());

        $request = Request::create('/foo/bar');
        self::assertSame('foo/bar', $request->path());
    }

    public function testDecodedPathMethod(): void {
        $request = Request::create('/foo%20bar');
        self::assertSame('foo bar', $request->decodedPath());
    }

    <<DataProvider('segmentProvider')>>
    public function testSegmentMethod(
        string $path,
        int $segment,
        string $expected,
    ): void {
        $request = Request::create($path);
        self::assertEquals($expected, $request->segment($segment, 'default'));
    }

    public function segmentProvider(): vec<(string, int, string)> {
        return vec[
            tuple('', 1, 'default'),
            tuple('foo/bar//baz', 1, 'foo'),
            tuple('foo/bar//baz', 2, 'bar'),
            tuple('foo/bar//baz', 3, 'baz'),
        ];
    }

    <<DataProvider('segmentsProvider')>>
    public function testSegmentsMethod(
        string $path,
        vec<string> $expected,
    ): void {
        $request = Request::create($path);
        self::assertEquals($expected, $request->segments());

        $request = Request::create('foo/bar');
        self::assertEquals(vec['foo', 'bar'], $request->segments());
    }

    public function segmentsProvider(): vec<(string, vec<string>)> {
        return vec[
            tuple('', vec[]),
            tuple('foo/bar', vec['foo', 'bar']),
            tuple('foo/bar//baz', vec['foo', 'bar', 'baz']),
            tuple('foo/0/bar', vec['foo', '0', 'bar']),
        ];
    }

    public function testUrlMethod(): void {
        $request = Request::create('http://foo.com/foo/bar?name=taylor');
        self::assertSame('http://foo.com/foo/bar', $request->url());

        $request = Request::create('http://foo.com/foo/bar/?');
        self::assertSame('http://foo.com/foo/bar', $request->url());
    }

    public function testFullUrlMethod(): void {
        $request = Request::create('http://foo.com/foo/bar?name=taylor');
        self::assertSame(
            'http://foo.com/foo/bar?name=taylor',
            $request->fullUrl(),
        );

        $request = Request::create('https://foo.com');
        self::assertSame('https://foo.com', $request->fullUrl());

        $request = Request::create('https://foo.com');
        self::assertSame(
            'https://foo.com/?coupon=foo',
            $request->fullUrlWithQuery(dict['coupon' => 'foo']),
        );

        $request = Request::create('https://foo.com?a=b');
        self::assertSame('https://foo.com/?a=b', $request->fullUrl());

        $request = Request::create('https://foo.com?a=b');
        self::assertSame(
            'https://foo.com/?a=b&coupon=foo',
            $request->fullUrlWithQuery(dict['coupon' => 'foo']),
        );

        $request = Request::create('https://foo.com?a=b');
        self::assertSame(
            'https://foo.com/?a=c',
            $request->fullUrlWithQuery(dict['a' => 'c']),
        );

        $request = Request::create('http://foo.com/foo/bar?name=taylor');
        self::assertSame(
            'http://foo.com/foo/bar?name=taylor',
            $request->fullUrlWithQuery(dict['name' => 'taylor']),
        );

        $request = Request::create('http://foo.com/foo/bar/?name=taylor');
        self::assertSame(
            'http://foo.com/foo/bar?name=graham',
            $request->fullUrlWithQuery(dict['name' => 'graham']),
        );

        $request = Request::create('https://foo.com');
        self::assertSame(
            'https://foo.com/?key=value%20with%20spaces',
            $request->fullUrlWithQuery(dict['key' => 'value with spaces']),
        );
    }

    public function testFullUrlWithoutQueryMethod(): void {
        $request = Request::create('http://foo.com/foo/bar?name=taylor&age=30');
        self::assertSame(
            'http://foo.com/foo/bar?age=30',
            $request->fullUrlWithoutQuery('name'),
        );

        $request = Request::create('http://foo.com/foo/bar?name=taylor&age=30');
        self::assertSame(
            'http://foo.com/foo/bar?age=30',
            $request->fullUrlWithoutQuery(vec['name']),
        );

        $request = Request::create(
            'http://foo.com/foo/bar?name=taylor&age=30&city=nyc',
        );
        self::assertSame(
            'http://foo.com/foo/bar?city=nyc',
            $request->fullUrlWithoutQuery(vec['name', 'age']),
        );

        $request = Request::create('http://foo.com/foo/bar?name=taylor');
        self::assertSame(
            'http://foo.com/foo/bar',
            $request->fullUrlWithoutQuery('name'),
        );

        $request = Request::create('http://foo.com/foo/bar');
        self::assertSame(
            'http://foo.com/foo/bar',
            $request->fullUrlWithoutQuery('name'),
        );

        $request = Request::create('https://foo.com?a=b&c=d');
        self::assertSame(
            'https://foo.com/?c=d',
            $request->fullUrlWithoutQuery('a'),
        );

        $request = Request::create('https://foo.com/?name=taylor&age=30');
        self::assertSame(
            'https://foo.com/?age=30',
            $request->fullUrlWithoutQuery('name'),
        );
    }

    public function testIsMethod(): void {
        $request = Request::create('/foo/bar');

        self::assertTrue($request->is('foo*'));
        self::assertFalse($request->is('bar*'));
        self::assertTrue($request->is('*bar*'));
        self::assertTrue($request->is('bar*', 'foo*', 'baz'));

        $request = Request::create('/');

        self::assertTrue($request->is('/'));
    }

    public function testFullUrlIsMethod(): void {
        $request = Request::create('http://example.com/foo/bar');

        self::assertTrue($request->fullUrlIs('http://example.com/foo/bar'));
        self::assertFalse($request->fullUrlIs('example.com*'));
        self::assertTrue($request->fullUrlIs('http://*'));
        self::assertTrue($request->fullUrlIs('*foo*'));
        self::assertTrue($request->fullUrlIs('*bar'));
        self::assertTrue($request->fullUrlIs('*'));
    }

    public function testRouteIsMethod(): void {
        $request = Request::create('/foo/bar');

        self::assertFalse($request->routeIs('foo.bar'));

        $request->setRouteResolver(() ==> {
            $route = self::route('/foo/bar')->name('foo.bar');
            $route->bind($request);

            return $route;
        });

        self::assertTrue($request->routeIs('foo.bar'));
        self::assertTrue($request->routeIs('foo*', '*bar'));
        self::assertFalse($request->routeIs('foo.foo'));
    }

    public function testRouteMethod(): void {
        $request = Request::create('/foo/bar');

        $request->setRouteResolver(() ==> {
            $route = self::route('/foo/{required}/{optional?}');
            $route->bind($request);

            return $route;
        });

        self::assertSame('bar', $request->route()?->parameter('required'));
        self::assertSame(
            'bar',
            $request->route()?->parameter('required', 'default'),
        );
        self::assertNull($request->route()?->parameter('optional'));
        self::assertSame(
            'default',
            $request->route()?->parameter('optional', 'default'),
        );
    }

    public function testAjaxMethod(): void {
        $request = Request::create('/');
        self::assertFalse($request->ajax());
        $request = Request::create(
            '/',
            'GET',
            dict[],
            dict[],
            dict[],
            dict['HTTP_X_REQUESTED_WITH' => 'XMLHttpRequest'],
            '{}',
        );
        self::assertTrue($request->ajax());
        $request = Request::create('/', 'POST');
        $request->headers['x-requested-with'] = 'XMLHttpRequest';
        self::assertTrue($request->ajax());
        $request->headers['x-requested-with'] = '';
        self::assertFalse($request->ajax());
    }

    public function testPrefetchMethod(): void {
        $request = Request::create('/');
        self::assertFalse($request->prefetch());

        $request->headers['x-moz'] = '';
        self::assertFalse($request->prefetch());
        $request->headers['x-moz'] = 'prefetch';
        self::assertTrue($request->prefetch());
        $request->headers['x-moz'] = 'Prefetch';
        self::assertTrue($request->prefetch());

        unset($request->headers['x-moz']);

        $request->headers['purpose'] = '';
        self::assertFalse($request->prefetch());
        $request->headers['purpose'] = 'prefetch';
        self::assertTrue($request->prefetch());
        $request->headers['purpose'] = 'Prefetch';
        self::assertTrue($request->prefetch());

        unset($request->headers['purpose']);

        $request->headers['sec-purpose'] = '';
        self::assertFalse($request->prefetch());
        $request->headers['sec-purpose'] = 'prefetch';
        self::assertTrue($request->prefetch());
        $request->headers['sec-purpose'] = 'Prefetch';
        self::assertTrue($request->prefetch());
        $request->headers['sec-purpose'] = 'prefetch;prerender';
        self::assertTrue($request->prefetch());
        $request->headers['sec-purpose'] = 'prefetch;anonymous-client-ip';
        self::assertTrue($request->prefetch());
        $request->headers['sec-purpose'] = 'Prefetch ;prerender';
        self::assertTrue($request->prefetch());
        $request->headers['sec-purpose'] = 'prefetchfoo';
        self::assertFalse($request->prefetch());
        $request->headers['sec-purpose'] = 'foo;prefetch';
        self::assertFalse($request->prefetch());
    }

    public function testPjaxMethod(): void {
        $request = Request::create(
            '/',
            'GET',
            dict[],
            dict[],
            dict[],
            dict['HTTP_X_PJAX' => 'true'],
            '{}',
        );
        self::assertTrue($request->pjax());
        $request->headers['x-pjax'] = 'false';
        self::assertTrue($request->pjax());
        unset($request->headers['x-pjax']);
        self::assertFalse($request->pjax());
        $request->headers['x-pjax'] = '';
        self::assertFalse($request->pjax());
    }

    public function testSecureMethod(): void {
        $request = Request::create('http://example.com');
        self::assertFalse($request->secure());
        $request = Request::create('https://example.com');
        self::assertTrue($request->secure());
    }

    public function testUserAgentMethod(): void {
        $request = Request::create(
            '/',
            'GET',
            dict[],
            dict[],
            dict[],
            dict['HTTP_USER_AGENT' => 'Laravel'],
        );

        self::assertSame('Laravel', $request->userAgent());
    }

    public function testHostMethod(): void {
        $request = Request::create('http://example.com');
        self::assertSame('example.com', $request->host());

        $request = Request::create('https://example.com');
        self::assertSame('example.com', $request->host());

        $request = Request::create('https://example.com:8080');
        self::assertSame('example.com', $request->host());

        $request = Request::create('http://example.com:8080');
        self::assertSame('example.com', $request->host());
    }

    public function testHttpHostMethod(): void {
        $request = Request::create('http://example.com');
        self::assertSame('example.com', $request->httpHost());

        $request = Request::create('https://example.com');
        self::assertSame('example.com', $request->httpHost());

        $request = Request::create('http://example.com:8080');
        self::assertSame('example.com:8080', $request->httpHost());

        $request = Request::create('https://example.com:8080');
        self::assertSame('example.com:8080', $request->httpHost());
    }

    public function testSchemeAndHttpHostMethod(): void {
        $request = Request::create('http://example.com');
        self::assertSame('http://example.com', $request->schemeAndHttpHost());

        $request = Request::create('https://example.com');
        self::assertSame('https://example.com', $request->schemeAndHttpHost());

        $request = Request::create('http://example.com:8080');
        self::assertSame(
            'http://example.com:8080',
            $request->schemeAndHttpHost(),
        );

        $request = Request::create('https://example.com:8080');
        self::assertSame(
            'https://example.com:8080',
            $request->schemeAndHttpHost(),
        );
    }

    public function testHasMethod(): void {
        $this->assertDataHasContract();
        $this->assertDataHasNestedContract();
    }

    public function testWhenHasMethod(): void {
        $this->assertDataWhenHasContract();
        $this->assertDataWhenHasNestedContract();
    }

    public function testWhenFilledMethod(): void {
        $this->assertDataWhenFilledContract();
        $this->assertDataWhenFilledNestedContract();
    }

    public function testWhenEnumMethod(): void {
        $this->assertDataWhenEnumContract();
    }

    public function testMissingMethod(): void {
        $this->assertDataMissingContract();
        $this->assertDataMissingNestedContract();
    }

    public function testWhenMissingMethod(): void {
        $this->assertDataWhenMissingContract();
        $this->assertDataWhenMissingNestedContract();
    }

    public function testHasAnyMethod(): void {
        $this->assertDataHasAnyContract();
        $this->assertDataHasAnyNestedContract();
    }

    public function testFilledMethod(): void {
        $this->assertDataFilledContract();
        $this->assertDataFilledNestedContract();
    }

    public function testIsNotFilledMethod(): void {
        $this->assertDataIsNotFilledContract();
        $this->assertDataIsNotFilledNestedContract();
    }

    public function testFilledAnyMethod(): void {
        $this->assertDataAnyFilledContract();
        $this->assertDataAnyFilledNestedContract();
    }

    public function testExistsMethod(): void {
        $this->assertDataExistsContract();
        $this->assertDataExistsNestedContract();
    }

    public function testInputMethod(): void {
        $request = Request::create('/', 'GET', dict['name' => 'Taylor']);
        self::assertSame('Taylor', $request->input('name'));
        self::assertSame('Taylor', $request->offsetGet('name'));
        self::assertSame('Bob', $request->input('foo', 'Bob'));

        $request = Request::create(
            '/',
            'GET',
            dict[],
            dict[],
            dict['file' => new UploadedFile(__FILE__, 'foo.php')],
        );
        self::assertInstanceOf(
            UploadedFile::class,
            $request->offsetGet('file'),
        );
    }

    public function testFluentMethod(): void {
        $request = Request::create('/', 'GET', dict[
            'user' => dict[
                'name' => 'Michael',
                'role' => 'admin',
            ],
            'users' => null,
        ]);
        self::assertSame(
            dict['name' => 'Michael', 'role' => 'admin'],
            $request->fluent('user')->toArray(),
        );
        self::assertSame(dict[], $request->fluent('users')->toArray());
        self::assertSame(dict[], $request->fluent('not_found')->toArray());
    }

    public function testStrMethod(): void {
        $this->assertDataStrContract();
    }

    public function testStringMethod(): void {
        $this->assertDataStringContract();
        $this->assertDataStringStrictContract();
    }

    public function testBooleanMethod(): void {
        $this->assertDataBooleanContract();
        $this->assertDataBooleanStrictContract();
        $this->assertDataBooleanStrictNativeValuesContract();
    }

    public function testIntegerMethod(): void {
        $this->assertDataIntegerContract();
        $this->assertDataIntegerStrictContract();
    }

    public function testFloatMethod(): void {
        $this->assertDataFloatContract();
        $this->assertDataFloatStrictContract();
    }

    public function testArrayMethod(): void {
        $this->assertDataArrayContract();
        $this->assertDataArrayArrayableContract();
    }

    public function testCollectMethod(): void {
        $this->assertDataCollectContract();
        $this->assertDataCollectNestedContract();
    }

    public function testDateMethod(): void {
        $this->assertDataDateContract();
    }

    public function testIntervalMethod(): void {
        $this->assertDataIntervalContract();
    }

    public function testUuidMethod(): void {
        $this->assertDataUuidContract();
    }

    public function testUlidMethod(): void {
        $this->assertDataUlidContract();
    }

    public function testEnumMethod(): void {
        $this->assertDataEnumContract();
        $this->assertDataEnumNestedContract();
    }

    public function testEnumsMethod(): void {
        $this->assertDataEnumsContract();
    }

    public function testArrayAccess(): void {
        $request = Request::create(
            '/',
            'GET',
            dict['name' => null, 'foo' => dict['bar' => null, 'baz' => '']],
        );

        $request->setRouteResolver(() ==> {
            $route = self::route('/foo/bar/{id}/{name}');
            $route->bind($request);
            $route->setParameter('id', 'foo');
            $route->setParameter('name', 'Taylor');

            return $route;
        });

        self::assertFalse($request->offsetExists('non-existent'));
        self::assertNull($request->offsetGet('non-existent'));

        self::assertTrue($request->offsetExists('name'));
        self::assertNull($request->offsetGet('name'));

        self::assertNotSame('Taylor', $request->offsetGet('name'));

        self::assertTrue($request->offsetExists('foo.bar'));
        self::assertNull($request->offsetGet('foo.bar'));
        self::assertTrue($request->offsetExists('foo.baz'));
        self::assertSame('', $request->offsetGet('foo.baz'));

        self::assertTrue($request->offsetExists('id'));
        self::assertSame('foo', $request->offsetGet('id'));
    }

    public function testArrayAccessWithoutRouteResolver(): void {
        $request = Request::create('/', 'GET', dict['name' => 'Taylor']);

        self::assertFalse($request->offsetExists('non-existent'));
        self::assertNull($request->offsetGet('non-existent'));

        self::assertTrue($request->offsetExists('name'));
        self::assertSame('Taylor', $request->offsetGet('name'));
    }

    public function testAllMethod(): void {
        $request = Request::create(
            '/',
            'GET',
            dict['name' => 'Taylor', 'age' => null],
        );
        self::assertEquals(
            dict['name' => 'Taylor', 'age' => null, 'email' => null],
            $request->all('name', 'age', 'email'),
        );
        self::assertEquals(dict['name' => 'Taylor'], $request->all('name'));
        self::assertEquals(
            dict['name' => 'Taylor', 'age' => null],
            $request->all(),
        );

        $request = Request::create(
            '/',
            'GET',
            dict['developer' => dict['name' => 'Taylor', 'age' => null]],
        );
        self::assertEquals(
            dict['developer' => dict['name' => 'Taylor', 'skills' => null]],
            $request->all('developer.name', 'developer.skills'),
        );
        self::assertEquals(
            dict['developer' => dict['name' => 'Taylor', 'skills' => null]],
            $request->all(vec['developer.name', 'developer.skills']),
        );
        self::assertEquals(
            dict['developer' => dict['age' => null]],
            $request->all('developer.age'),
        );
        self::assertEquals(
            dict['developer' => dict['skills' => null]],
            $request->all('developer.skills'),
        );
        self::assertEquals(
            dict['developer' => dict['name' => 'Taylor', 'age' => null]],
            $request->all(),
        );
    }

    public function testKeysMethod(): void {
        $request = Request::create(
            '/',
            'GET',
            dict['name' => 'Taylor', 'age' => null],
        );
        self::assertEquals(vec['name', 'age'], $request->keys());

        $files = dict[
            'foo' => dict[
                'size' => 500,
                'name' => 'foo.jpg',
                'tmp_name' => __FILE__,
                'type' => 'blah',
                'error' => null,
            ],
        ];
        $request = Request::create('/', 'GET', dict[], dict[], $files);
        self::assertEquals(vec['foo'], $request->keys());

        $request = Request::create(
            '/',
            'GET',
            dict['name' => 'Taylor'],
            dict[],
            $files,
        );
        self::assertEquals(vec['name', 'foo'], $request->keys());
    }

    public function testOnlyMethod(): void {
        $this->assertDataOnlyContract();
        $this->assertDataOnlyNestedContract();
    }

    public function testExceptMethod(): void {
        $this->assertDataExceptContract();
        $this->assertDataExceptNestedContract();
    }

    public function testNullValues(): void {
        $this->assertDataNullValuesContract();
        $this->assertDataNullValuesIgnoreDefaultsContract();
        $this->assertDataNestedNullValuesContract();
    }

    public function testQueryMethod(): void {
        $request = Request::create('/', 'GET', dict['name' => 'Taylor']);
        self::assertSame(dict['name' => 'Taylor'], $request->query());
        self::assertSame('Taylor', $request->query('name'));
        self::assertSame('Taylor', $request->query('name', 'Amir'));
        self::assertSame('Bob', $request->query('foo', 'Bob'));
        $all = $request->query(null) as dict<_, _>;
        self::assertSame('Taylor', idx($all, 'name'));

        $request = Request::create(
            '/',
            'GET',
            dict['hello' => 'world', 'user' => vec['Taylor', 'Mohamed Said']],
        );
        self::assertSame(
            vec['Taylor', 'Mohamed Said'],
            $request->query('user'),
        );
        self::assertSame(
            dict['hello' => 'world', 'user' => vec['Taylor', 'Mohamed Said']],
            $request->query,
        );

        $request = Request::create(
            '/?hello=world&user[]=Taylor&user[]=Mohamed%20Said',
            'GET',
            dict[],
        );
        self::assertSame(
            dict[0 => 'Taylor', 1 => 'Mohamed Said'],
            $request->query('user'),
        );
        self::assertSame(
            dict[
                'hello' => 'world',
                'user' => dict[0 => 'Taylor', 1 => 'Mohamed Said'],
            ],
            $request->query,
        );
    }

    public function testPostMethod(): void {
        $request = Request::create('/', 'POST', dict['name' => 'Taylor']);
        self::assertSame(dict['name' => 'Taylor'], $request->post());
        self::assertSame('Taylor', $request->post('name'));
        self::assertSame('Taylor', $request->post('name', 'Amir'));
        self::assertSame('Bob', $request->post('foo', 'Bob'));
        $all = $request->post(null) as dict<_, _>;
        self::assertSame('Taylor', idx($all, 'name'));
    }

    public function testCookieMethod(): void {
        $request =
            Request::create('/', 'GET', dict[], dict['name' => 'Taylor']);
        self::assertSame(dict['name' => 'Taylor'], $request->cookies);
        self::assertSame('Taylor', $request->cookie('name'));
        self::assertSame('Taylor', $request->cookie('name', 'Amir'));
        self::assertSame('Bob', $request->cookie('foo', 'Bob'));
        $all = $request->cookies;
        self::assertSame('Taylor', idx($all, 'name'));
    }

    public function testHasCookieMethod(): void {
        $request = Request::create('/', 'GET', dict[], dict['foo' => 'bar']);
        self::assertTrue($request->hasCookie('foo'));
        self::assertFalse($request->hasCookie('qu'));
    }

    public function testFileMethod(): void {
        $files = dict[
            'foo' => dict[
                'size' => 500,
                'name' => 'foo.jpg',
                'tmp_name' => __FILE__,
                'type' => 'blah',
                'error' => null,
            ],
        ];
        $request = Request::create('/', 'GET', dict[], dict[], $files);
        self::assertInstanceOf(UploadedFile::class, $request->file('foo'));
    }

    public function testHasFileMethod(): void {
        $request = Request::create('/', 'GET', dict[], dict[], dict[]);
        self::assertFalse($request->hasFile('foo'));

        $files = dict[
            'foo' => dict[
                'size' => 500,
                'name' => 'foo.jpg',
                'tmp_name' => __FILE__,
                'type' => 'blah',
                'error' => null,
            ],
        ];
        $request = Request::create('/', 'GET', dict[], dict[], $files);
        self::assertTrue($request->hasFile('foo'));
        self::assertFalse($request->hasFile('bar'));
    }

    public function testServerMethod(): void {
        $request = Request::create(
            '/',
            'GET',
            dict[],
            dict[],
            dict[],
            dict['foo' => 'bar'],
        );
        self::assertSame('bar', $request->server('foo'));
        self::assertSame('bar', $request->server('foo.doesnt.exist', 'bar'));
        $all = $request->server(null) as dict<_, _>;
        self::assertSame('bar', idx($all, 'foo'));
    }

    public function testMergeMethod(): void {
        $request = Request::create('/', 'GET', dict['name' => 'Taylor']);
        $merge = dict['buddy' => 'Dayle'];
        $request->merge($merge);
        self::assertSame('Taylor', $request->input('name'));
        self::assertSame('Dayle', $request->input('buddy'));
    }

    public function testMergeMethodTreatsAsterisksAsLiteralKeys(): void {
        $request = Request::create('/', 'GET', dict[]);
        $request->merge(dict['*' => 226]);
        self::assertSame(226, idx($request->all(), '*'));

        $request = Request::create(
            '/',
            'GET',
            dict['organisation_id' => 10, 'name' => 'Taylor'],
        );
        $request->merge(dict['*' => 226]);
        self::assertSame(10, $request->input('organisation_id'));
        self::assertSame('Taylor', $request->input('name'));
        self::assertSame(226, idx($request->all(), '*'));

        $request = Request::create('/', 'GET', dict[
            'profile' => dict[
                'name' => 'Taylor',
                'email' => 'taylor@laravel.com',
            ],
        ]);
        $request->merge(dict['profile.*' => 'masked']);
        self::assertSame('Taylor', $request->input('profile.name'));
        self::assertSame(
            'taylor@laravel.com',
            $request->input('profile.email'),
        );
        self::assertSame(
            'masked',
            idx((idx($request->all(), 'profile') as dict<_, _>), '*'),
        );

        $request = Request::create('/', 'GET', dict[
            'profile' => dict[
                'name' => 'Taylor',
                'email' => 'taylor@laravel.com',
            ],
        ]);
        $request->merge(dict['profile.name' => 'Otwell']);
        self::assertSame('Otwell', $request->input('profile.name'));
        self::assertSame(
            'taylor@laravel.com',
            $request->input('profile.email'),
        );
    }

    public function testMergeMethodTreatsAsterisksAsLiteralKeysOnJsonRequests(
    ): void {
        $request = Request::create(
            '/',
            'POST',
            dict[],
            dict[],
            dict[],
            dict['CONTENT_TYPE' => 'application/json'],
            \json_encode(dict['organisation_id' => 10, 'name' => 'Taylor'])
                as string,
        );
        $request->merge(dict['*' => 226]);
        self::assertSame(10, $request->input('organisation_id'));
        self::assertSame('Taylor', $request->input('name'));
        self::assertSame(226, idx($request->all(), '*'));
    }

    public function testMergeIfMissingMethod(): void {
        $request = Request::create('/', 'GET', dict['name' => 'Taylor']);
        $merge = dict['boolean_setting' => 0];
        $request->mergeIfMissing($merge);
        self::assertSame('Taylor', $request->input('name'));
        self::assertSame(0, $request->input('boolean_setting'));

        $request = Request::create(
            '/',
            'GET',
            dict['name' => 'Taylor', 'boolean_setting' => 1],
        );
        $merge = dict['boolean_setting' => 0];
        $request->mergeIfMissing($merge);
        self::assertSame('Taylor', $request->input('name'));
        self::assertSame(1, $request->input('boolean_setting'));

        $request = Request::create('/', 'GET', dict[
            'user' => dict[
                'first_name' => 'Taylor',
                'email' => 'taylor@laravel.com',
            ],
        ]);
        $merge = dict['user.last_name' => 'Otwell'];
        $request->mergeIfMissing($merge);
        self::assertSame('Otwell', $request->input('user.last_name'));

        $request = Request::create('/', 'GET', dict[
            'user' => dict[
                'first_name' => 'Taylor',
                'email' => 'taylor@laravel.com',
            ],
        ]);
        $merge = dict['user.first_name' => 'John'];
        $request->mergeIfMissing($merge);
        self::assertSame('Taylor', $request->input('user.first_name'));
    }

    public function testMergeIfMissingMethodTreatsAsterisksAsLiteralKeys(
    ): void {
        $request = Request::create(
            '/',
            'GET',
            dict['organisation_id' => 10, 'name' => 'Taylor'],
        );
        $request->mergeIfMissing(dict['*' => 226]);
        self::assertSame(10, $request->input('organisation_id'));
        self::assertSame('Taylor', $request->input('name'));
        self::assertSame(226, idx($request->all(), '*'));
    }

    public function testReplaceMethod(): void {
        $request = Request::create('/', 'GET', dict['name' => 'Taylor']);
        $replace = dict['buddy' => 'Dayle'];
        $request->replace($replace);
        self::assertNull($request->input('name'));
        self::assertSame('Dayle', $request->input('buddy'));
    }

    public function testOffsetUnsetMethod(): void {
        $request = Request::create('/', 'HEAD', dict['name' => 'Taylor']);
        $request->offsetUnset('name');
        self::assertNull($request->input('name'));
    }

    public function testHeaderMethod(): void {
        $request = Request::create(
            '/',
            'GET',
            dict[],
            dict[],
            dict[],
            dict['HTTP_DO_THIS' => 'foo'],
        );
        self::assertSame('foo', $request->header('do-this'));
        self::assertSame('default', $request->header('do-that', 'default'));
        $all = $request->headers;
        self::assertSame('foo', idx($all, 'do-this'));
    }

    public function testBearerTokenMethod(): void {
        $request = self::withServer(
            dict['HTTP_AUTHORIZATION' => 'Bearer fooBearerbar'],
        );
        self::assertSame('fooBearerbar', $request->bearerToken());

        $request = self::withServer(
            dict['HTTP_AUTHORIZATION' => 'bearer fooBearerbar'],
        );
        self::assertSame('fooBearerbar', $request->bearerToken());

        $request = self::withServer(
            dict['HTTP_AUTHORIZATION' => 'Basic foo, Bearer bar'],
        );
        self::assertSame('bar', $request->bearerToken());

        $request =
            self::withServer(dict['HTTP_AUTHORIZATION' => 'Bearer foo,bar']);
        self::assertSame('foo', $request->bearerToken());

        $request =
            self::withServer(dict['HTTP_AUTHORIZATION' => 'bearer foo,bar']);
        self::assertSame('foo', $request->bearerToken());

        $request = self::withServer(dict['HTTP_AUTHORIZATION' => 'foo,bar']);
        self::assertNull($request->bearerToken());
    }

    public function testJSONMethod(): void {
        $payload = dict['name' => 'taylor'];
        $request = Request::create(
            '/',
            'GET',
            dict[],
            dict[],
            dict[],
            dict['CONTENT_TYPE' => 'application/json'],
            \json_encode($payload) as string,
        );
        self::assertSame('taylor', idx($request->json(), 'name'));
        self::assertSame('taylor', idx($request->json(), 'name', 'Otwell'));
        self::assertSame(
            'Moharami',
            idx($request->json(), 'family', 'Moharami'),
        );
        self::assertSame('taylor', $request->input('name'));
        $data = $request->json();
        self::assertEquals($payload, $data);
    }

    public function testJSONMethodDecodesTopLevelZero(): void {
        $request = Request::create(
            '/',
            'POST',
            dict[],
            dict[],
            dict[],
            dict['CONTENT_TYPE' => 'application/json'],
            '0',
        );

        self::assertSame(dict[0 => 0], $request->json());
    }

    public function testJSONEmulatingPHPBuiltInServer(): void {
        $payload = dict['name' => 'taylor'];
        $content = \json_encode($payload) as string;
        $request = Request::create(
            '/',
            'GET',
            dict[],
            dict[],
            dict[],
            dict[
                'HTTP_CONTENT_TYPE' => 'application/json',
                'HTTP_CONTENT_LENGTH' => Str\length($content),
            ],
            $content,
        );
        self::assertTrue($request->isJson());
        $data = $request->json();
        self::assertEquals($payload, $data);

        $data = $request->all();
        self::assertEquals($payload, $data);
    }

    public function getPrefersCases(
    ): vec<(string, \Illuminate\Http\Concerns\OfferedContentTypes, ?string)> {
        return vec[
            tuple('application/json', vec['json'], 'json'),
            tuple('application/json', vec['html', 'json'], 'json'),
            tuple(
                'application/foo+json',
                'application/foo+json',
                'application/foo+json',
            ),
            tuple('application/foo+json', 'json', 'json'),
            tuple(
                'application/json;q=0.5, text/html;q=1.0',
                vec['json', 'html'],
                'html',
            ),
            tuple(
                'application/json;q=0.5, text/plain;q=1.0, text/html;q=1.0',
                vec['json', 'txt', 'html'],
                'txt',
            ),
            tuple('application/*', 'json', 'json'),
            tuple('application/json; charset=utf-8', 'json', 'json'),
            tuple('application/xml; charset=utf-8', vec['html', 'json'], null),
            tuple('application/json, text/html', vec['html', 'json'], 'json'),
            tuple(
                'application/json;q=0.4, text/html;q=0.6',
                vec['html', 'json'],
                'html',
            ),

            tuple(
                'application/json; charset=utf-8',
                'application/json',
                'application/json',
            ),
            tuple(
                'application/json, text/html',
                vec['text/html', 'application/json'],
                'application/json',
            ),
            tuple(
                'application/json;q=0.4, text/html;q=0.6',
                vec['text/html', 'application/json'],
                'text/html',
            ),
            tuple(
                'application/json;q=0.4, text/html;q=0.6',
                vec['application/json', 'text/html'],
                'text/html',
            ),

            tuple('*/*; charset=utf-8', 'json', 'json'),
            tuple('application/*', 'application/json', 'application/json'),
            tuple('application/*', 'application/xml', 'application/xml'),
            tuple('application/*', 'text/html', null),
        ];
    }

    <<DataProvider('getPrefersCases')>>
    public function testPrefersMethod(
        string $accept,
        \Illuminate\Http\Concerns\OfferedContentTypes $prefers,
        ?string $expected,
    ): void {
        self::assertSame(
            $expected,
            self::withAccept($accept)->prefers($prefers),
        );
    }

    public function testAllInputReturnsInputAndFiles(): void {
        $file = new UploadedFile(__FILE__, 'photo.jpg');
        $request = Request::create(
            '/?boom=breeze',
            'GET',
            dict['foo' => 'bar'],
            dict[],
            dict['baz' => $file],
        );
        self::assertEquals(
            dict['foo' => 'bar', 'baz' => $file, 'boom' => 'breeze'],
            $request->all(),
        );
    }

    public function testAllInputReturnsNestedInputAndFiles(): void {
        $file = new UploadedFile(__FILE__, 'photo.jpg');
        $request = Request::create(
            '/?boom=breeze',
            'GET',
            dict['foo' => dict['bar' => 'baz']],
            dict[],
            dict['foo' => dict['photo' => $file]],
        );
        self::assertEquals(
            dict[
                'foo' => dict['bar' => 'baz', 'photo' => $file],
                'boom' => 'breeze',
            ],
            $request->all(),
        );
    }

    public function testAllInputPrefersInputOverFilesForCollidingKeys(): void {
        $file = new UploadedFile(__FILE__, 'email.txt');
        $request = Request::create(
            '/',
            'POST',
            dict['email' => 'taylor@laravel.com'],
            dict[],
            dict['email' => $file],
        );

        self::assertSame(
            dict['email' => 'taylor@laravel.com'],
            $request->all(),
        );
        self::assertSame(
            dict['email' => 'taylor@laravel.com'],
            $request->only('email'),
        );
        self::assertInstanceOf(UploadedFile::class, $request->file('email'));
    }

    public function testAllInputPreservesInputKeyOrderWhenFilesAreMerged(
    ): void {
        $file = new UploadedFile(__FILE__, 'photo.jpg');
        $request = Request::create(
            '/',
            'POST',
            dict[
                'items' =>
                    vec[dict['name' => 'first'], dict['name' => 'second']],
            ],
            dict[],
            dict[
                'items' => dict[1 => dict['photo' => $file]],
            ],
        );

        $items = idx($request->all(), 'items') as vec<_>;

        self::assertSame(vec[0, 1], \HH\Lib\Vec\keys($items));
        $second = $items[1] as dict<_, _>;
        self::assertSame('second', idx($second, 'name'));
        self::assertInstanceOf(UploadedFile::class, idx($second, 'photo'));
    }

    public function testAllInputReturnsInputAfterReplace(): void {
        $request = Request::create(
            '/?boom=breeze',
            'GET',
            dict['foo' => dict['bar' => 'baz']],
        );
        $request->replace(
            dict['foo' => dict['bar' => 'baz'], 'boom' => 'breeze'],
        );
        self::assertEquals(
            dict['foo' => dict['bar' => 'baz'], 'boom' => 'breeze'],
            $request->all(),
        );
    }

    public function testAllInputWithNumericKeysReturnsInputAfterReplace(
    ): void {
        $request1 =
            Request::create('/', 'POST', dict[0 => 'A', 1 => 'B', 2 => 'C']);
        $request1->replace(dict[0 => 'A', 1 => 'B', 2 => 'C']);
        self::assertEquals(
            dict[0 => 'A', 1 => 'B', 2 => 'C'],
            $request1->all(),
        );

        $request2 =
            Request::create('/', 'POST', dict[1 => 'A', 2 => 'B', 3 => 'C']);
        $request2->replace(dict[1 => 'A', 2 => 'B', 3 => 'C']);
        self::assertEquals(
            dict[1 => 'A', 2 => 'B', 3 => 'C'],
            $request2->all(),
        );
    }

    public function testAllInputAllowsEmptyInputValueToBeReplacedByFile(
    ): void {
        $file = new UploadedFile(__FILE__, 'avatar.jpg');
        $request = Request::create(
            '/',
            'POST',
            dict['avatar' => ''],
            dict[],
            dict['avatar' => $file],
        );

        $result = $request->all();

        self::assertInstanceOf(UploadedFile::class, idx($result, 'avatar'));
        self::assertSame(
            'avatar.jpg',
            (idx($result, 'avatar') as UploadedFile)->getClientOriginalName(),
        );
    }

    public function testAllInputAllowsNullInputValueToBeReplacedByFile(): void {
        $file = new UploadedFile(__FILE__, 'avatar.jpg');
        $request = Request::create(
            '/',
            'POST',
            dict['avatar' => null],
            dict[],
            dict['avatar' => $file],
        );

        $result = $request->all();

        self::assertInstanceOf(UploadedFile::class, idx($result, 'avatar'));
    }

    public function testAllInputAllowsEmptyArrayToBeReplacedByFile(): void {
        $file = new UploadedFile(__FILE__, 'avatar.jpg');
        $request = Request::create(
            '/',
            'POST',
            dict['avatar' => vec[]],
            dict[],
            dict['avatar' => $file],
        );

        $result = $request->all();

        self::assertInstanceOf(UploadedFile::class, idx($result, 'avatar'));
    }

    public function testAllInputPreservesNonEmptyInputValueOverFile(): void {
        $file = new UploadedFile(__FILE__, 'avatar.jpg');
        $request = Request::create(
            '/',
            'POST',
            dict['avatar' => 'kept-value'],
            dict[],
            dict['avatar' => $file],
        );

        $result = $request->all();

        self::assertSame('kept-value', idx($result, 'avatar'));
        self::assertInstanceOf(UploadedFile::class, $request->file('avatar'));
    }

    public function testAllInputAllowsEmptyNestedInputToBeReplacedByFile(
    ): void {
        $file = new UploadedFile(__FILE__, 'photo.jpg');
        $request = Request::create(
            '/',
            'POST',
            dict['profile' => dict['avatar' => '']],
            dict[],
            dict['profile' => dict['avatar' => $file]],
        );

        $profile = idx($request->all(), 'profile') as dict<_, _>;

        self::assertInstanceOf(UploadedFile::class, idx($profile, 'avatar'));
        self::assertSame(
            'photo.jpg',
            (idx($profile, 'avatar') as UploadedFile)->getClientOriginalName(),
        );
    }

    public function testAllInputPreservesNonEmptyNestedInputOverFile(): void {
        $file = new UploadedFile(__FILE__, 'photo.jpg');
        $file2 = new UploadedFile(__FILE__, 'bio.txt');
        $request = Request::create(
            '/',
            'POST',
            dict['profile' => dict['name' => 'Taylor', 'avatar' => '']],
            dict[],
            dict['profile' => dict['avatar' => $file, 'bio' => $file2]],
        );

        $profile = idx($request->all(), 'profile') as dict<_, _>;

        self::assertSame('Taylor', idx($profile, 'name'));
        self::assertInstanceOf(UploadedFile::class, idx($profile, 'avatar'));
        // The 'bio' key doesn't have a collision, so it should be from files
        self::assertInstanceOf(UploadedFile::class, idx($profile, 'bio'));
    }

    public function testInputWithEmptyFilename(): void {
        $invalidFiles = dict[
            'file' => dict[
                'name' => null,
                'type' => null,
                'tmp_name' => null,
                'error' => 4,
                'size' => 0,
            ],
        ];

        $baseRequest = Request::create(
            '/?boom=breeze',
            'GET',
            dict['foo' => dict['bar' => 'baz']],
            dict[],
            $invalidFiles,
        );

        $request = Request::createFromBase($baseRequest);

        self::assertNull($request->file('file'));
    }

    public function testMultipleFileUploadWithEmptyValue(): void {
        $invalidFiles = dict[
            'file' => dict[
                'name' => vec[''],
                'type' => vec[''],
                'tmp_name' => vec[''],
                'error' => vec[4],
                'size' => vec[0],
            ],
        ];

        $baseRequest = Request::create(
            '/?boom=breeze',
            'GET',
            dict['foo' => dict['bar' => 'baz']],
            dict[],
            $invalidFiles,
        );

        $request = Request::createFromBase($baseRequest);

        self::assertEmpty($request->allFiles());
    }

    public function testOldMethodCallsSession(): void {
        $request = Request::create('/');
        $session = new Store('test', new NullSessionHandler());
        $session->flashInput(dict['foo' => 'boom']);
        $request->setLaravelSession($session);
        self::assertSame('boom', $request->old('foo', 'bar'));
    }

    public function testOldMethodCallsSessionWhenDefaultIsArray(): void {
        $request = Request::create('/');
        $session = new Store('test', new NullSessionHandler());
        $request->setLaravelSession($session);
        self::assertSame(vec['bar'], $request->old('foo', vec['bar']));
    }

    public function testFlushMethodCallsSession(): void {
        $request = Request::create('/');
        $session = new Store('test', new NullSessionHandler());
        $session->flashInput(dict['foo' => 'bar']);
        $session->ageFlashData();
        $request->setLaravelSession($session);
        $request->flush();
        self::assertSame(dict[], $session->getOldInput());
        self::assertContains('_old_input', self::flashed($session));
    }

    public function testExpectsJson(): void {
        $request = self::withAccept('application/json');
        self::assertTrue($request->expectsJson());

        $request = self::withAccept('*/*');
        self::assertFalse($request->expectsJson());

        $request = self::withServer(dict[
            'HTTP_ACCEPT' => '*/*',
            'HTTP_X_REQUESTED_WITH' => 'XMLHttpRequest',
        ]);
        self::assertTrue($request->expectsJson());

        $request = self::withServer(dict[
            'HTTP_ACCEPT' => null,
            'HTTP_X_REQUESTED_WITH' => 'XMLHttpRequest',
        ]);
        self::assertTrue($request->expectsJson());

        $request = self::withServer(dict[
            'HTTP_ACCEPT' => '*/*',
            'HTTP_X_REQUESTED_WITH' => 'XMLHttpRequest',
            'HTTP_X_PJAX' => 'true',
        ]);
        self::assertFalse($request->expectsJson());

        $request = self::withAccept('text/html');
        self::assertFalse($request->expectsJson());

        $request = self::withServer(dict[
            'HTTP_ACCEPT' => 'text/html',
            'HTTP_X_REQUESTED_WITH' => 'XMLHttpRequest',
        ]);
        self::assertFalse($request->expectsJson());

        $request = self::withServer(dict[
            'HTTP_ACCEPT' => 'text/html',
            'HTTP_X_REQUESTED_WITH' => 'XMLHttpRequest',
            'HTTP_X_PJAX' => 'true',
        ]);
        self::assertFalse($request->expectsJson());
    }

    public function testFormatReturnsAcceptableFormat(): void {
        $request = self::withAccept('application/json');
        self::assertSame('json', $request->format());
        self::assertTrue($request->wantsJson());

        $request = self::withAccept('application/json; charset=utf-8');
        self::assertSame('json', $request->format());
        self::assertTrue($request->wantsJson());

        $request = self::withAccept('application/atom+xml');
        self::assertSame('atom', $request->format());
        self::assertFalse($request->wantsJson());

        $request = self::withAccept('is/not/known');
        self::assertSame('html', $request->format());
        self::assertSame('foo', $request->format('foo'));
    }

    public function testWantsMarkdown(): void {
        $request = self::withAccept('text/markdown');
        self::assertTrue($request->wantsMarkdown());

        $request = self::withAccept('text/markdown; charset=utf-8');
        self::assertTrue($request->wantsMarkdown());

        $request = self::withAccept('application/json');
        self::assertFalse($request->wantsMarkdown());

        $request = self::withAccept('text/html');
        self::assertFalse($request->wantsMarkdown());
    }

    public function testAcceptsMarkdown(): void {
        $request = self::withAccept('text/markdown');
        self::assertTrue($request->acceptsMarkdown());

        $request = self::withAccept('text/html, text/markdown');
        self::assertFalse($request->wantsMarkdown());
        self::assertTrue($request->acceptsMarkdown());

        $request = self::withAccept('application/json');
        self::assertFalse($request->acceptsMarkdown());
    }

    public function testMatchesType(): void {
        self::assertTrue(
            Request::matchesType('application/json', 'application/json'),
        );

        self::assertTrue(
            Request::matchesType(
                'application/json',
                'application/vnd.api+json',
            ),
        );
        self::assertTrue(
            Request::matchesType('application/xml', 'application/atom+xml'),
        );

        self::assertFalse(
            Request::matchesType(
                'application/vnd.api+json',
                'application/json',
            ),
        );
        self::assertFalse(
            Request::matchesType('application/json', 'application/xml'),
        );
        self::assertFalse(
            Request::matchesType('application/json', 'text/json'),
        );
        self::assertFalse(Request::matchesType('json', 'application/json'));
    }

    public function testFormatReturnsAcceptsJson(): void {
        $request = self::withAccept('application/json');
        self::assertSame('json', $request->format());
        self::assertTrue($request->accepts('application/json'));
        self::assertTrue($request->accepts('application/baz+json'));
        self::assertTrue($request->acceptsJson());
        self::assertFalse($request->acceptsHtml());

        $request = self::withAccept('application/foo+json');
        self::assertTrue($request->accepts('application/foo+json'));
        self::assertFalse($request->accepts('application/bar+json'));
        self::assertFalse($request->accepts('application/json'));

        $request = self::withAccept('application/*');
        self::assertTrue($request->accepts('application/xml'));
        self::assertTrue($request->accepts('application/json'));
    }

    public function testFormatReturnsAcceptsHtml(): void {
        $request = self::withAccept('text/html');
        self::assertSame('html', $request->format());
        self::assertTrue($request->accepts('text/html'));
        self::assertTrue($request->acceptsHtml());
        self::assertFalse($request->acceptsJson());

        $request = self::withAccept('text/*');
        self::assertTrue($request->accepts('text/html'));
        self::assertTrue($request->accepts('text/plain'));
    }

    public function testFormatReturnsAcceptsAll(): void {
        $request = self::withAccept('*/*');
        self::assertSame('html', $request->format());
        self::assertTrue($request->accepts('text/html'));
        self::assertTrue($request->accepts('foo/bar'));
        self::assertTrue($request->accepts('application/baz+xml'));
        self::assertTrue($request->acceptsHtml());
        self::assertTrue($request->acceptsJson());

        $request = self::withAccept('*');
        self::assertSame('html', $request->format());
        self::assertTrue($request->accepts('text/html'));
        self::assertTrue($request->accepts('foo/bar'));
        self::assertTrue($request->accepts('application/baz+xml'));
        self::assertTrue($request->acceptsHtml());
        self::assertTrue($request->acceptsJson());
    }

    public function testFormatReturnsAcceptsMultiple(): void {
        $request = self::withAccept('application/json,text/*');
        self::assertTrue(
            $request->accepts(vec['text/html', 'application/json']),
        );
        self::assertTrue($request->accepts('text/html'));
        self::assertTrue($request->accepts('text/foo'));
        self::assertTrue($request->accepts('application/json'));
        self::assertTrue($request->accepts('application/baz+json'));
    }

    public function testFormatReturnsAcceptsCharset(): void {
        $request = self::withAccept('application/json; charset=utf-8');
        self::assertTrue(
            $request->accepts(vec['text/html', 'application/json']),
        );
        self::assertFalse($request->accepts('text/html'));
        self::assertFalse($request->accepts('text/foo'));
        self::assertTrue($request->accepts('application/json'));
        self::assertTrue($request->accepts('application/baz+json'));
    }

    public function testWantsJsonRespectsHeaderChanges(): void {
        $request = self::withAccept('*/*');

        self::assertFalse($request->wantsJson());

        self::assertTrue($request->acceptsAnyContentType());

        $request->headers['accept'] = 'application/json';

        self::assertTrue($request->wantsJson());
    }

    public function testAcceptsJsonRespectsHeaderChanges(): void {
        $request = self::withAccept('*/*');

        self::assertTrue($request->acceptsAnyContentType());

        $request->headers['accept'] = 'application/json';

        self::assertTrue($request->acceptsJson());
    }

    public function testPrefersRespectsHeaderChanges(): void {
        $request = self::withAccept('*/*');

        self::assertTrue($request->acceptsAnyContentType());

        $request->headers['accept'] = 'application/json';

        self::assertSame('json', $request->prefers(vec['html', 'json']));
    }

    public function testWantsJsonWorksWhenHeaderSetBeforeFirstCall(): void {
        $request = self::withServer(dict[]);

        $request->headers['accept'] = 'application/json';

        self::assertTrue($request->wantsJson());
    }

    public function testCacheClearedWhenTransitioningFromUnsetToSetHeader(
    ): void {
        $request = self::withServer(dict[]);

        $request->getAcceptableContentTypes();

        $request->headers['accept'] = 'application/json';

        self::assertTrue($request->wantsJson());
        self::assertTrue($request->acceptsJson());
    }

    public function testAcceptsJsonWorksWhenHeaderChangedMultipleTimes(): void {
        $request = self::withAccept('text/html');

        self::assertFalse($request->acceptsJson());

        $request->headers['accept'] = 'application/json';
        self::assertTrue($request->acceptsJson());

        $request->headers['accept'] = 'text/html';
        self::assertFalse($request->acceptsJson());

        $request->headers['accept'] = 'application/json';
        self::assertTrue($request->acceptsJson());
    }

    public function testBadAcceptHeader(): void {
        $request = self::withAccept(
            'Mozilla/5.0 (Windows; U; Windows NT 5.1; pt-PT; rv:1.9.1.2) Gecko/20090729 Firefox/3.5.2 (.NET CLR 3.5.30729)',
        );
        self::assertFalse(
            $request->accepts(vec['text/html', 'application/json']),
        );
        self::assertFalse($request->accepts('text/html'));
        self::assertFalse($request->accepts('text/foo'));
        self::assertFalse($request->accepts('application/json'));
        self::assertFalse($request->accepts('application/baz+json'));
        self::assertFalse($request->acceptsHtml());
        self::assertFalse($request->acceptsJson());

        // Should not be handled as regex.
        $request = self::withAccept('.+/.+');
        self::assertFalse($request->accepts('application/json'));
        self::assertFalse($request->accepts('application/baz+json'));

        // Should not produce compilation error on invalid regex.
        $request = self::withAccept('(/(');
        self::assertFalse($request->accepts('text/html'));
    }

    public function testCaseInsensitiveAcceptHeader(): void {
        $request = self::withAccept('APPLICATION/JSON');
        self::assertTrue(
            $request->accepts(vec['text/html', 'application/json']),
        );

        $request = self::withAccept('AppLiCaTion/JsOn');
        self::assertTrue(
            $request->accepts(vec['text/html', 'application/json']),
        );

        $request = self::withAccept('APPLICATION/*');
        self::assertTrue(
            $request->accepts(vec['text/html', 'application/json']),
        );

        $request = self::withAccept('APPLICATION/JSON');
        self::assertTrue($request->expectsJson());
    }

    <<DataProvider('jsonContentTypeCases')>>
    public function testIsJsonIsCaseInsensitive(string $contentType): void {
        $request = Request::create(
            '/',
            'POST',
            dict[],
            dict[],
            dict[],
            dict['CONTENT_TYPE' => $contentType],
            \json_encode(dict['name' => 'taylor']) as string,
        );

        self::assertTrue($request->isJson());
        self::assertSame('taylor', $request->input('name'));
        self::assertSame(dict['name' => 'taylor'], $request->all());
    }

    public function testIsJsonIsFalseForNonJsonContentTypesRegardlessOfCase(
    ): void {
        $request = Request::create(
            '/',
            'POST',
            dict[],
            dict[],
            dict[],
            dict['CONTENT_TYPE' => 'APPLICATION/X-WWW-FORM-URLENCODED'],
        );
        self::assertFalse($request->isJson());

        $request = Request::create(
            '/',
            'POST',
            dict[],
            dict[],
            dict[],
            dict['CONTENT_TYPE' => 'Text/Plain'],
        );
        self::assertFalse($request->isJson());

        $request = Request::create('/', 'POST');
        self::assertFalse($request->isJson());
    }

    public function jsonContentTypeCases(): dict<string, vec<string>> {
        return dict[
            'lowercase' => vec['application/json'],
            'uppercase' => vec['APPLICATION/JSON'],
            'mixed case' => vec['Application/Json'],
            'uppercase with charset' => vec['application/JSON; charset=UTF-8'],
            'uppercase structured suffix' => vec['application/vnd.api+JSON'],
        ];
    }

    public function testSessionMethod(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> Request::create('/')->session(),
            'Session store not set on request.',
        );
    }

    public function testHasSessionMethod(): void {
        $request = Request::create('/');

        self::assertFalse($request->hasSession());

        $session = new Store('test', new NullSessionHandler());
        $request->setLaravelSession($session);

        self::assertTrue($request->hasSession());
    }

    public async function testGetSessionMethodWithLaravelSession(
    ): Awaitable<void> {
        $request = Request::create('/');

        $laravelSession = new Store('test', new NullSessionHandler());
        $request->setLaravelSession($laravelSession);

        $session = $request->getSession();
        self::assertSame($laravelSession, $session);

        self::assertTrue(await $session->start());
        self::assertTrue($laravelSession->isStarted());
    }

    public function testGetSessionMethodWithoutLaravelSession(): void {
        self::assertThrows(
            \UnexpectedValueException::class,
            () ==> Request::create('/')->getSession(),
            'There is currently no session available.',
        );
    }

    public function testUserResolverMakesUserAvailableAsMagicProperty(): void {
        $request = self::withAccept('application/json');
        $request->setUserResolver(() ==> 'user');
        self::assertSame('user', $request->user<string>());
    }

    public function testFingerprintMethod(): void {
        $request = self::withServer(dict[]);
        $request->setRouteResolver(() ==> {
            $route = self::route('/foo/bar/{id}');
            $route->bind($request);

            return $route;
        });

        self::assertEquals(40, Str\length($request->fingerprint()));
    }

    public function testFingerprintWithoutRoute(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> self::withServer(dict[])->fingerprint(),
            'Unable to generate fingerprint. Route unavailable.',
        );
    }

    public function testNonJsonRequestDoesntFillRequestBodyParams(): void {
        $params = dict['foo' => 'bar'];

        $getRequest = Request::create('/', 'GET', $params);
        self::assertSame(dict[], $getRequest->form);
        self::assertEquals($getRequest->query, $params);

        $postRequest = Request::create('/', 'POST', $params);
        self::assertEquals($postRequest->form, $params);
        self::assertSame(dict[], $postRequest->query);
    }

    public function testMagicMethods(): void {
        // Simulates QueryStrings.
        $request =
            Request::create('/', 'GET', dict['foo' => 'bar', 'empty' => '']);

        // Parameter 'foo' is 'bar', then it ISSET and is NOT EMPTY.
        self::assertSame('bar', $request->input('foo'));
        self::assertTrue($request->input('foo') is nonnull);
        self::assertNotEmpty($request->input('foo'));

        // Parameter 'empty' is '', then it ISSET and is EMPTY.
        self::assertSame('', $request->input('empty'));
        self::assertTrue($request->input('empty') is nonnull);
        self::assertEmpty($request->input('empty'));

        // Parameter 'undefined' is undefined/null, then it NOT ISSET and is EMPTY.
        self::assertNull($request->input('undefined'));
        self::assertFalse($request->input('undefined') is nonnull);
        self::assertEmpty($request->input('undefined'));

        // Simulates Route parameters.
        $request = Request::create(
            '/example/bar',
            'GET',
            dict['xyz' => 'overwritten'],
        );
        $request->setRouteResolver(() ==> {
            $route = self::route('/example/{foo}/{xyz?}/{undefined?}');
            $route->bind($request);

            return $route;
        });

        // Router parameter 'foo' is 'bar', then it ISSET and is NOT EMPTY.
        self::assertSame('bar', $request->offsetGet('foo'));
        self::assertTrue($request->offsetGet('foo') is nonnull);
        self::assertNotEmpty($request->offsetGet('foo'));

        // Router parameter 'undefined' is undefined/null, then it NOT ISSET and is EMPTY.
        self::assertNull($request->offsetGet('undefined'));
        self::assertFalse($request->offsetGet('undefined') is nonnull);
        self::assertEmpty($request->offsetGet('undefined'));

        // Special case: router parameter 'xyz' is 'overwritten' by QueryString, then it ISSET and is NOT EMPTY.
        // Basically, QueryStrings have priority over router parameters.
        self::assertSame('overwritten', $request->offsetGet('xyz'));
        self::assertTrue($request->offsetGet('foo') is nonnull);
        self::assertNotEmpty($request->offsetGet('foo'));

        // Simulates empty QueryString and Routes.
        $request = Request::create('/');
        $request->setRouteResolver(() ==> {
            $route = self::route('/');
            $route->bind($request);

            return $route;
        });

        // Parameter 'undefined' is undefined/null, then it NOT ISSET and is EMPTY.
        self::assertNull($request->offsetGet('undefined'));
        self::assertFalse($request->offsetGet('undefined') is nonnull);
        self::assertEmpty($request->offsetGet('undefined'));

        // Special case: simulates empty QueryString and Routes, without the Route Resolver.
        // It'll happen when you try to get a parameter outside a route.
        $request = Request::create('/');

        // Parameter 'undefined' is undefined/null, then it NOT ISSET and is EMPTY.
        self::assertNull($request->input('undefined'));
        self::assertFalse($request->input('undefined') is nonnull);
        self::assertEmpty($request->input('undefined'));
    }

    public function testMagicMethodsPreferInputOverFilesForCollidingKeys(
    ): void {
        $file = new UploadedFile(__FILE__, 'email.txt');
        $request = Request::create(
            '/',
            'POST',
            dict['email' => 'taylor@laravel.com'],
            dict[],
            dict['email' => $file],
        );

        self::assertSame('taylor@laravel.com', $request->input('email'));
        self::assertSame('taylor@laravel.com', $request->offsetGet('email'));
    }

    public function testMagicMethodsMergeNestedInputAndFilesWhilePreferringInput(
    ): void {
        $avatar = new UploadedFile(__FILE__, 'avatar.jpg');
        $collision = new UploadedFile(__FILE__, 'name.txt');
        $request = Request::create(
            '/',
            'POST',
            dict['profile' => dict['name' => 'Taylor']],
            dict[],
            dict['profile' => dict['name' => $collision, 'avatar' => $avatar]],
        );

        $expected = dict[
            'name' => 'Taylor',
            'avatar' => $request->file('profile.avatar'),
        ];

        self::assertSame($expected, $request->offsetGet('profile'));
        self::assertSame(dict['profile' => $expected], $request->all());
    }

    public function testHttpRequestFlashCallsSessionFlashInputWithInputData(
    ): void {
        $session = new Store('test', new NullSessionHandler());
        $request = Request::create(
            '/',
            'GET',
            dict['name' => 'Taylor', 'email' => 'foo'],
        );
        $request->setLaravelSession($session);
        $request->flash();
        self::assertSame(
            dict['name' => 'Taylor', 'email' => 'foo'],
            $session->getOldInput(),
        );
        self::assertContains('_old_input', self::flashed($session));
    }

    public function testHttpRequestFlashOnlyCallsFlashWithProperParameters(
    ): void {
        $session = new Store('test', new NullSessionHandler());
        $request = Request::create(
            '/',
            'GET',
            dict['name' => 'Taylor', 'email' => 'foo'],
        );
        $request->setLaravelSession($session);
        $request->flashOnly(vec['name']);
        self::assertSame(dict['name' => 'Taylor'], $session->getOldInput());
        self::assertContains('_old_input', self::flashed($session));
    }

    public function testHttpRequestFlashExceptCallsFlashWithProperParameters(
    ): void {
        $session = new Store('test', new NullSessionHandler());
        $request = Request::create(
            '/',
            'GET',
            dict['name' => 'Taylor', 'email' => 'foo'],
        );
        $request->setLaravelSession($session);
        $request->flashExcept(vec['email']);
        self::assertSame(dict['name' => 'Taylor'], $session->getOldInput());
        self::assertContains('_old_input', self::flashed($session));
    }

    public function testCreatingJsonRequestFromBaseDoesNotTriggerRequestPropertyDeprecation(
    ): void {
        $request = Request::createFromBase(Request::create(
            '/',
            'POST',
            dict[],
            dict[],
            dict[],
            dict['CONTENT_TYPE' => 'application/json'],
            '{"hello":"world"}',
        ));

        self::assertTrue($request->isJson());
        self::assertSame('world', $request->input('hello'));
    }

    public function testJsonRequestsCanMergeDataIntoJsonRequest(): void {
        $base = Request::create(
            '/',
            'POST',
            dict[],
            dict[],
            dict[],
            dict['CONTENT_TYPE' => 'application/json'],
            '{"first":"Taylor","last":"Otwell"}',
        );
        $request = Request::createFromBase($base);

        $request->merge(dict[
            'name' => (string)($request->get('first') as string).
                ' '.
                ($request->get('last') as string),
        ]);

        self::assertSame('Taylor Otwell', $request->get('name'));
    }

    public function testItCanHaveObjectsInJsonPayload(): void {
        $base = Request::create(
            '/',
            'POST',
            dict[],
            dict[],
            dict[],
            dict['CONTENT_TYPE' => 'application/json'],
            '{"framework":{"name":"Laravel"}}',
        );
        $request = Request::createFromBase($base);

        self::assertSame(dict['name' => 'Laravel'], $request->get('framework'));
    }

    public function testJsonRequestFillsRequestBodyParams(): void {
        $body = dict[
            'foo' => 'bar',
            'baz' => vec['qux'],
        ];

        $server = dict[
            'CONTENT_TYPE' => 'application/json',
        ];

        $base = Request::create(
            '/',
            'GET',
            dict[],
            dict[],
            dict[],
            $server,
            \json_encode($body) as string,
        );

        $request = Request::createFromBase($base);

        self::assertEquals($body, $request->post());
    }

    public function testImageMethod(): void {
        $files = dict[
            'avatar' => dict[
                'size' => 500,
                'name' => 'avatar.jpg',
                'tmp_name' => __FILE__,
                'type' => 'image/jpeg',
                'error' => null,
            ],
        ];
        $request = Request::create('/', 'GET', dict[], dict[], $files);
        self::assertInstanceOf(
            \Illuminate\Image\Image::class,
            $request->image('avatar'),
        );
    }

    public function testImageMethodReturnsNullForMissingKey(): void {
        $request = Request::create('/', 'GET', dict[], dict[], dict[]);
        self::assertNull($request->image('avatar'));
    }

    // Not upstream: Laravel's uri() and the Symfony accessors it inherits.
    public function testUriAndSymfonyAccessors(): void {
        $request = Request::create(
            'https://example.com:8443/foo/bar?baz=1',
            'PUT',
            dict[],
            dict[],
            dict[],
            dict[
                'HTTP_ACCEPT_LANGUAGE' =>
                    'fr-CH, fr;q=0.9, en;q=0.8, de;q=0.7, *;q=0.5',
                'HTTP_X_REQUESTED_WITH' => 'XMLHttpRequest',
                'CONTENT_TYPE' => 'application/json; charset=utf-8',
            ],
            '{"a":1}',
        );

        self::assertSame(
            'https://example.com:8443/foo/bar?baz=1',
            $request->uri()->value(),
        );
        self::assertSame('PUT', $request->getMethod());
        self::assertTrue($request->isMethod('put'));
        self::assertFalse($request->isMethodSafe());
        self::assertSame('https', $request->getScheme());
        self::assertTrue($request->isSecure());
        self::assertSame('example.com', $request->getHost());
        self::assertSame(8443, $request->getPort());
        self::assertSame('example.com:8443', $request->getHttpHost());
        self::assertSame(
            'https://example.com:8443',
            $request->getSchemeAndHttpHost(),
        );
        self::assertSame('/foo/bar?baz=1', $request->getRequestUri());
        self::assertSame('/foo/bar', $request->getPathInfo());
        self::assertSame('baz=1', $request->getQueryString());
        self::assertSame('127.0.0.1', $request->getClientIp());
        self::assertSame(vec['127.0.0.1'], $request->getClientIps());
        self::assertSame('{"a":1}', $request->getContent());
        self::assertTrue($request->isXmlHttpRequest());
        self::assertSame('json', $request->getContentTypeFormat());
        self::assertSame(
            vec['fr_CH', 'fr', 'en', 'de', '*'],
            $request->getLanguages(),
        );
        self::assertSame('fr_CH', $request->getPreferredLanguage());
        self::assertSame('en', $request->getPreferredLanguage(vec['en', 'de']));
        self::assertSame('fr', $request->getPreferredLanguage(vec['de', 'fr']));
        self::assertSame('de', $request->getPreferredLanguage(vec['de', 'it']));
        self::assertSame(80, Request::create('http://example.com')->getPort());
    }

    // Not upstream: the Request::validate() macro FoundationServiceProvider
    // registers.
    public function testValidateMacro(): void {
        $request =
            Request::create('/', 'POST', dict['name' => 'Taylor', 'x' => 1]);
        self::assertSame(
            dict['name' => 'Taylor'],
            $request->validate(dict[
                'name' => vec[
                    \Illuminate\Validation\Validator::required(),
                ],
            ]),
        );

        try {
            Request::create('/', 'POST')->validateWithBag(
                'login',
                dict[
                    'name' => vec[\Illuminate\Validation\Validator::required()],
                ],
            );
            self::fail('Expected a ValidationException.');
        } catch (\Illuminate\Validation\ValidationException $exception) {
            self::assertSame('login', $exception->errorBag);
        }
    }

    public function testItDoesNotGenerateJsonErrorsForEmptyContent(): void {
        self::assertSame(dict[], Request::create('', 'GET')->json());
    }

    public function testItClampsValues(): void {
        $this->assertDataClampContract();
    }

    public function testCreateReadsSymfonyServerDefaults(): void {
        $request = Request::create('http://user:secret@example.com:8080/a?b=c');

        self::assertSame('Symfony', $request->userAgent());
        self::assertSame('127.0.0.1', $request->ip());
        self::assertSame('/a?b=c', $request->server('REQUEST_URI'));
        self::assertSame('b=c', $request->server('QUERY_STRING'));
        self::assertSame(8080, $request->server('SERVER_PORT'));
        self::assertSame('user', $request->getUser());
        self::assertSame('secret', $request->getPassword());

        $request = Request::create('/', 'POST', dict['a' => 'b']);
        self::assertSame(
            'application/x-www-form-urlencoded',
            $request->header('content-type'),
        );
        self::assertSame('form', $request->getContentTypeFormat());
    }

    public function testCreateRejectsAmbiguousUris(): void {
        self::assertThrows(
            \UnexpectedValueException::class,
            () ==> Request::create('/foo\\bar'),
            'Invalid URI: A URI cannot contain a backslash.',
        );
        self::assertThrows(
            \UnexpectedValueException::class,
            () ==> Request::create(" /foo"),
            'Invalid URI: A URI must not start nor end with ASCII control characters or spaces.',
        );
        self::assertThrows(
            \UnexpectedValueException::class,
            () ==> Request::create("/foo\nbar"),
            'Invalid URI: A URI cannot contain CR/LF/TAB characters.',
        );
    }

    protected static function arrayToDataFactory(
        dict<arraykey, mixed> $data,
    ): Request {
        return Request::create('/', 'GET', $data);
    }

    private static function withServer(dict<string, mixed> $server): Request {
        return Request::create('/', 'GET', dict[], dict[], dict[], $server);
    }

    private static function withAccept(string $accept): Request {
        return self::withServer(dict['HTTP_ACCEPT' => $accept]);
    }

    private static function route(string $uri): Route {
        return new Route(
            vec[\Hacklar\Method::GET],
            $uri,
            async $_ ==> new Response('hello'),
        );
    }

    public function testSymfonyAccessors(): void {
        $request = Request::create(
            'https://user:secret@example.com/path',
            'GET',
            dict[],
            dict[],
            dict[],
            dict[
                'HTTP_IF_NONE_MATCH' => '"a", W/"b" ,"c"',
                'HTTP_CACHE_CONTROL' => 'max-age=0, no-cache',
                'HTTP_PREFER' => 'safe',
                'HTTP_ACCEPT_CHARSET' => 'iso-8859-5;q=0.5, utf-8',
                'HTTP_ACCEPT_ENCODING' => 'gzip;q=0.8, br',
                'HTTP_ACCEPT' => 'application/json, text/html;q=0.9',
                'HTTP_AUTHORIZATION' => 'Basic '.\base64_encode('user:secret'),
            ],
        );
        self::assertSame(vec['"a"', 'W/"b"', '"c"'], $request->getETags());
        self::assertTrue($request->isNoCache());
        self::assertTrue($request->preferSafeContent());
        self::assertSame(vec['utf-8', 'iso-8859-5'], $request->getCharsets());
        self::assertSame(vec['br', 'gzip'], $request->getEncodings());
        self::assertSame('user:secret', $request->getUserInfo());
        self::assertTrue($request->isMethodCacheable());
        self::assertTrue($request->isMethodIdempotent());
        self::assertSame(
            'https://example.com/other',
            $request->getUriForPath('/other'),
        );

        self::assertSame('json', $request->getPreferredFormat());
        self::assertSame('html', $request->getRequestFormat());
        $request->setRequestFormat('xml');
        self::assertSame('xml', $request->getRequestFormat());
        self::assertSame('xml', $request->getPreferredFormat());

        self::assertSame(
            'json',
            $request->getFormat('application/json; charset=utf-8'),
        );
        self::assertSame(vec['text/html'], Request::getMimeTypes('html'));
        $request->setFormat('csv', vec['text/csv']);
        self::assertSame('csv', $request->getFormat('text/csv'));
        self::assertSame(vec['text/csv'], Request::getMimeTypes('csv'));

        $request->setMethod('post');
        self::assertSame('POST', $request->getRealMethod());
        self::assertFalse($request->isMethodCacheable());
        self::assertFalse($request->isMethodIdempotent());

        self::assertSame('', Request::normalizeQueryString(null));
        self::assertSame(
            'a=1&b=2&c%5B0%5D=x',
            Request::normalizeQueryString('c[]=x&b=2&a=1'),
        );

        self::assertFalse($request->hasPreviousSession());
        $request->setSession(
            new Store('laravel_session', new NullSessionHandler()),
        );
        self::assertFalse($request->hasPreviousSession());
        $plain = Request::create('http://example.com/', 'GET', dict[], dict[
            'laravel_session' => 'id',
        ]);
        $plain->setSession(
            new Store('laravel_session', new NullSessionHandler()),
        );
        self::assertTrue($plain->hasPreviousSession());
        self::assertFalse($plain->preferSafeContent());
    }

    private static function flashed(Store $session): vec<mixed> {
        $keys = $session->get('_flash.new', vec[]);
        return $keys is vec<_> ? $keys : vec[];
    }
}

<<__EntryPoint>>
async function laravel_http_http_request_test(): Awaitable<void> {
    await (new HttpRequestTest())->run();
}
