namespace Hacklar\Test\Laravel\Routing;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{Route, Router, UrlGenerator};

/**
 * Port of laravel/framework tests/Routing/RoutingUrlGeneratorTest.php.
 *
 * Hack differences: the generator is built from the configured origin and
 * signing key rather than the current request, and route() takes the
 * router; route parameters are a dict<string, string> keyed by name, so
 * Laravel's positional parameters are named here and unused ones become
 * the query string. A missing route throws RouteNotFoundException with
 * Laravel's message.
 * Left out: the request base-URL and subfolder cases
 * (testBasicGenerationWithRequestBaseUrl*, testRoutesMaintainRequestScheme,
 * testRoutesWithDomainsThroughProxy, testPreviousPathWithBaseUrl: URLs
 * come from the configured origin, not the request); controller-string
 * routes (testControllerRoutes*); UrlRoutable binding fields
 * (testRoutableInterfaceRouting*: parameters are strings); positional
 * and integer parameters (testUrlGenerationForControllersRequiresPassingOfRequiredParameters,
 * testUrlGenerationThrowsExceptionForMissingParametersWithMeaningfulMessage,
 * testPassedParametersHavePrecedenceOverDefaults,
 * testComplexRouteGenerationWithDefaults*,
 * testDefaultsCanBeCombinedWithExtraQueryParameters,
 * testUrlGenerationWithOptionalParameters); enum parameters
 * (testRouteGenerationWith*Enums); the signed-URL cases, ported in
 * Integration/Routing/UrlSigningTest and tests/url_generation.hack
 * (testSignedUrl*, testSignatureExpiration*, testSignedRelativeUrl,
 * testNumericQueryParameters*, testEncodedNumericQueryParameters*);
 * testPrevious and testPreviousPath (static previous() over the
 * request's session, covered by tests/url_generation.hack);
 * testEncodedRouteParametersAreNotEncodedAgain (no EncodedParameter
 * wrapper; parameters are plain strings);
 * testFluentRouteNameDefinitions, testHttpOnlyRoutes and
 * testHttpsRoutesWithDomains (no per-route http/https action flags).
 * The wildcard groups above, by name:
 * testBasicGenerationWithRequestBaseUrlWithSubfolder,
 * testBasicGenerationWithRequestBaseUrlWithSubfolderAndFileSuffix,
 * testBasicGenerationWithRequestBaseUrlWithFileSuffix,
 * testControllerRoutesWithADefaultNamespace,
 * testControllerRoutesOutsideOfDefaultNamespace,
 * testRoutableInterfaceRoutingWithCustomBindingField,
 * testRoutableInterfaceRoutingAsQueryString,
 * testRoutableInterfaceRoutingWithSeparateBindingFieldOnlyForSecondParameter,
 * testRoutableInterfaceRoutingWithSingleParameter,
 * testRoutesWithDomainsStripsProtocols,
 * testNumericQueryParametersAreUrlEncoded,
 * testEncodedNumericQueryParametersAreNotEncodedAgain,
 * testSignatureExpirationIsReadFromTheRawQueryString,
 * testSignatureExpirationRejectsArraysFromTheRawQueryString,
 * testSignedUrlWithArraySignatureReturnsFalseWithoutWarning,
 * testSignedUrlWithArrayExpiresReturnsFalse,
 * testSignedUrlDoesNotTrustForwardedPrefixToChangeThePathBeingVerified,
 * testSignedUrlImplicitModelBinding,
 * testSignedUrlParameterCannotBeNamedSignature,
 * testSignedUrlParameterCannotBeNamedExpires,
 * testRouteGenerationWithBackedEnums,
 * testRouteGenerationWithNestedBackedEnums,
 * testRouteGenerationWithUnitEnums,
 * testRouteGenerationWithNestedUnitEnums, testSignedUrlWithKeyResolver,
 * testComplexRouteGenerationWithDefaultsAndBindingFields,
 * testComplexRouteGenerationWithDefaultsAndMixedParameterSyntax.
 */
final class RoutingUrlGeneratorTest extends TestCase {
    private static function url(
        string $origin = 'http://www.foo.com',
    ): UrlGenerator {
        return new UrlGenerator($origin, \HH\Lib\Str\repeat('k', 32));
    }

    private static function handler(): (function(
        Request,
    ): Awaitable<Response>) {
        return async $_ ==> new Response('', 200);
    }

    public function testBasicGeneration(): void {
        $url = self::url();
        self::assertSame('http://www.foo.com/foo/bar', $url->to('foo/bar'));
        self::assertSame(
            'https://www.foo.com/foo/bar',
            $url->to('foo/bar', vec[], true),
        );
        self::assertSame(
            'https://www.foo.com/foo/bar/baz/boom',
            $url->to('foo/bar', vec['baz', 'boom'], true),
        );
        self::assertSame(
            'https://www.foo.com/foo/bar/baz?foo=bar',
            $url->to('foo/bar?foo=bar', vec['baz'], true),
        );

        $url = self::url('https://www.foo.com');
        self::assertSame('https://www.foo.com/foo/bar', $url->to('foo/bar'));
    }

    public function testQueryGeneration(): void {
        $url = self::url();
        self::assertSame('http://www.foo.com/foo/bar', $url->query('foo/bar'));
        self::assertSame(
            'http://www.foo.com/foo/bar?0=foo',
            $url->query('foo/bar', dict[0 => 'foo']),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar?baz=boom',
            $url->query('foo/bar', dict['baz' => 'boom']),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar?baz=zee&zal=bee',
            $url->query('foo/bar?baz=boom&zal=bee', dict['baz' => 'zee']),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar?zal=bee',
            $url->query('foo/bar?baz=boom&zal=bee', dict['baz' => null]),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar?baz=boom',
            $url->query('foo/bar?baz=boom', dict['nonexist' => null]),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar',
            $url->query('foo/bar?baz=boom', dict['baz' => null]),
        );
        self::assertSame(
            'https://www.foo.com/foo/bar/baz?foo=bar&zal=bee',
            $url->query(
                'foo/bar?foo=bar',
                dict['zal' => 'bee'],
                vec['baz'],
                true,
            ),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar?baz[0]=boom&baz[1]=bam&baz[2]=bim',
            \urldecode(
                $url->query(
                    'foo/bar',
                    dict['baz' => vec['boom', 'bam', 'bim']],
                ),
            ),
        );
    }

    public function testAssetGeneration(): void {
        $url = self::url('http://www.foo.com/index.php');
        self::assertSame('http://www.foo.com/foo/bar', $url->asset('foo/bar'));
        self::assertSame(
            'https://www.foo.com/foo/bar',
            $url->asset('foo/bar', true),
        );
    }

    public function testBasicGenerationWithHostFormatting(): void {
        $url = self::url();
        $router = new Router();
        $router->get('/named-route', self::handler())->name('plain');
        $url->formatHostUsing(
            ($host, $_) ==> \HH\Lib\Str\replace($host, 'foo.com', 'foo.org'),
        );

        self::assertSame('http://www.foo.org/foo/bar', $url->to('foo/bar'));
        self::assertSame(
            '/named-route',
            $url->route($router, 'plain', dict[], false),
        );
    }

    public function testBasicGenerationWithPathFormatting(): void {
        $url = self::url();
        $router = new Router();
        $router->get('/named-route', self::handler())->name('plain');
        $url->formatPathUsing(($path, $_) ==> '/something'.$path);

        self::assertSame(
            'http://www.foo.com/something/foo/bar',
            $url->to('foo/bar'),
        );
        self::assertSame(
            '/something/named-route',
            $url->route($router, 'plain', dict[], false),
        );
    }

    public function testUrlFormattersShouldReceiveTargetRoute(): void {
        $url = self::url('http://abc.com');
        $router = new Router();
        $router->get('/bar', self::handler())->name('plain');
        $url->formatHostUsing(
            ($root, ?Route $route) ==>
                $route is nonnull ? 'http://bar.com' : $root,
        );
        $url->formatPathUsing(
            ($path, ?Route $route) ==> $route is nonnull ? '/foo' : $path,
        );

        self::assertSame('http://abc.com/foo/bar', $url->to('foo/bar'));
        self::assertSame('http://bar.com/foo', $url->route($router, 'plain'));
    }

    public function testBasicRouteGeneration(): void {
        $url = self::url();
        $router = new Router();
        $router->get('/', self::handler())->name('plain');
        $router->get('foo/bar', self::handler())->name('foo');
        $router->get('foo/bar/{baz}/breeze/{boom}', self::handler())
            ->name('bar');
        $router->get('foo/bar/{baz}', self::handler())->name('foobar');
        $router->get('foo/bar/{baz?}', self::handler())->name('optional');
        $router->get('foo/bar/åαф/{baz}', self::handler())
            ->name('foobarbaz');
        $url->defaults(dict['locale' => 'en']);
        $router->get('foo', self::handler())
            ->name('defaults')
            ->domain('{locale}.example.com');

        self::assertSame('/', $url->route($router, 'plain', dict[], false));
        self::assertSame(
            '/?foo=bar',
            $url->route($router, 'plain', dict['foo' => 'bar'], false),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar',
            $url->route($router, 'foo'),
        );
        self::assertSame(
            '/foo/bar',
            $url->route($router, 'foo', dict[], false),
        );
        self::assertSame(
            '/foo/bar?foo=bar',
            $url->route($router, 'foo', dict['foo' => 'bar'], false),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar/otwell/breeze/taylor?fly=wall',
            $url->route(
                $router,
                'bar',
                dict['boom' => 'taylor', 'baz' => 'otwell', 'fly' => 'wall'],
            ),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar/0',
            $url->route($router, 'foobar', dict['baz' => '0']),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar',
            $url->route($router, 'optional'),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar',
            $url->route($router, 'optional', dict['baz' => '']),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar/0',
            $url->route($router, 'optional', dict['baz' => '0']),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar?wall=woz',
            $url->route($router, 'optional', dict['wall' => 'woz']),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar/%C3%A5%CE%B1%D1%84/%C3%A5%CE%B1%D1%84',
            $url->route($router, 'foobarbaz', dict['baz' => 'åαф']),
        );
        self::assertSame(
            'http://en.example.com/foo',
            $url->route($router, 'defaults'),
        );
    }

    public function testRoutesWithDomains(): void {
        $url = self::url();
        $router = new Router();
        $router->get('foo/bar', self::handler())
            ->name('foo')
            ->domain('sub.foo.com');
        $router->get('foo/bar/{baz}', self::handler())
            ->name('bar')
            ->domain('sub.{foo}.com');

        self::assertSame(
            'http://sub.foo.com/foo/bar',
            $url->route($router, 'foo'),
        );
        self::assertSame(
            'http://sub.taylor.com/foo/bar/otwell',
            $url->route(
                $router,
                'bar',
                dict['foo' => 'taylor', 'baz' => 'otwell'],
            ),
        );
        self::assertSame(
            '/foo/bar/otwell',
            $url->route(
                $router,
                'bar',
                dict['foo' => 'taylor', 'baz' => 'otwell'],
                false,
            ),
        );
    }

    public function testRoutesWithDomainsAndPorts(): void {
        $url = self::url('http://www.foo.com:8080');
        $router = new Router();
        $router->get('foo/bar', self::handler())
            ->name('foo')
            ->domain('sub.foo.com');
        $router->get('foo/bar/{baz}', self::handler())
            ->name('bar')
            ->domain('sub.{foo}.com');

        self::assertSame(
            'http://sub.foo.com:8080/foo/bar',
            $url->route($router, 'foo'),
        );
        self::assertSame(
            'http://sub.taylor.com:8080/foo/bar/otwell',
            $url->route(
                $router,
                'bar',
                dict['foo' => 'taylor', 'baz' => 'otwell'],
            ),
        );
    }

    public function testSetAssetUrl(): void {
        $url = self::url();
        $url->useOrigin('https://www.bar.com');
        self::assertSame('http://www.bar.com/foo/bar', $url->to('foo/bar'));
        self::assertSame('http://www.bar.com/foo/bar', $url->asset('foo/bar'));

        $url->useAssetOrigin('https://www.foo.com');
        self::assertNotSame('https://www.foo.com/foo/bar', $url->to('foo/bar'));
        self::assertSame('https://www.foo.com/foo/bar', $url->asset('foo/bar'));
        self::assertSame(
            'https://www.foo.com/foo/bar',
            $url->asset('foo/bar', true),
        );
        self::assertSame(
            'https://www.foo.com/foo/bar',
            $url->asset('foo/bar', false),
        );
    }

    public function testUseRootUrl(): void {
        $url = self::url();
        $url->useOrigin('https://www.bar.com');
        self::assertSame('http://www.bar.com/foo/bar', $url->to('foo/bar'));
        $url->useOrigin('http://www.foo.com/');
        self::assertSame('http://www.foo.com/bar', $url->to('/bar'));

        $url = self::url();
        $router = new Router();
        $url->forceScheme('https');
        $router->get('/foo', self::handler())->name('plain');
        self::assertSame(
            'https://www.foo.com/foo',
            $url->route($router, 'plain'),
        );
        $url->useOrigin('https://www.bar.com');
        self::assertSame(
            'https://www.bar.com/foo',
            $url->route($router, 'plain'),
        );
    }

    public function testForceHttps(): void {
        $url = self::url();
        $router = new Router();
        $url->forceHttps();
        $router->get('/foo', self::handler())->name('plain');
        self::assertSame(
            'https://www.foo.com/foo',
            $url->route($router, 'plain'),
        );
    }

    public function testRouteNotDefinedException(): void {
        self::assertThrows(
            \HackCompat\Routing\RouteNotFoundException::class,
            () ==> self::url()->route(new Router(), 'not_exists_route'),
            'Route [not_exists_route] not defined.',
        );
    }

    public function testRouteParametersContainingPercentSignsAreEncoded(
    ): void {
        $url = self::url();
        $router = new Router();
        $router->get('foo/{bar}', self::handler())->name('foo');

        self::assertSame(
            'http://www.foo.com/foo/%2566oo',
            $url->route($router, 'foo', dict['bar' => '%66oo']),
        );
        self::assertSame(
            'http://www.foo.com/foo/100%25',
            $url->route($router, 'foo', dict['bar' => '100%']),
        );
        self::assertSame(
            'http://www.foo.com/foo/bar',
            $url->route($router, 'foo', dict['bar' => 'bar']),
        );
    }

    public function testMissingNamedRouteResolution(): void {
        $url = self::url();
        $url->resolveMissingNamedRoutesUsing(
            ($name, $_parameters, $absolute) ==>
                'test-url'.($absolute ? '' : '-relative').'?'.$name,
        );
        self::assertSame('test-url?foo', $url->route(new Router(), 'foo'));
        self::assertSame(
            'test-url-relative?foo',
            $url->route(new Router(), 'foo', dict[], false),
        );
    }
}

<<__EntryPoint>>
async function laravel_routing_routing_url_generator_test(): Awaitable<void> {
    await (new RoutingUrlGeneratorTest())->run();
}
