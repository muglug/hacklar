namespace Hacklar\Test\Laravel\Validation;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Foundation\Exceptions\Handler;
use type Illuminate\Http\Client\{ConnectionException, Factory as HttpFactory};
use type Illuminate\Support\Facades\{Exceptions, Facade};
use type Illuminate\Validation\NotPwnedVerifier;

/**
 * Port of laravel/framework tests/Validation/ValidationNotPwnedVerifierTest.php.
 *
 * testDnsDown binds the exception handler in the global container and
 * fakes it with Exceptions::fake(), where Laravel binds an
 * ExceptionHandlerFake; the verifier reports through the Exceptions
 * facade, as report() does upstream.
 */
final class ValidationNotPwnedVerifierTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Container::setInstance(null);
    }

    public function testEmptyValues(): void {
        foreach (vec['', false, 0] as $password) {
            $http = new HttpFactory();
            $http->fake();

            $verifier = new NotPwnedVerifier($http);

            self::assertFalse(
                $verifier->verify(
                    shape('value' => $password, 'threshold' => 0),
                ),
            );

            $http->assertNothingSent();
        }
    }

    public function testApiResponseGoesWrong(): void {
        $http = new HttpFactory();
        $http->fake(
            dict['api.pwnedpasswords.com/*' => HttpFactory::response('', 200)],
        );

        $verifier = new NotPwnedVerifier($http);

        self::assertTrue(
            $verifier->verify(shape('value' => 123123123, 'threshold' => 0)),
        );

        $http->assertSentCount(1);
    }

    public function testApiGoesDown(): void {
        $http = new HttpFactory();
        $http->fake(
            dict['api.pwnedpasswords.com/*' => HttpFactory::response('', 500)],
        );

        $verifier = new NotPwnedVerifier($http);

        self::assertTrue(
            $verifier->verify(shape('value' => 123123123, 'threshold' => 0)),
        );

        $http->assertSentCount(1);
    }

    public function testMagicHashDoesNotCauseFalsePositive(): void {
        // "aaroZmOk" produces a SHA-1 hash that is all digits prefixed with
        // "0E", which PHP treats as scientific notation during loose
        // comparison.
        $password = 'aaroZmOk';
        /* HAKANA_IGNORE[RedundantTypeComparison] sha1() is untyped in the hhi. */
        $hash = Str\uppercase(\sha1($password) as string);
        $hashPrefix = Str\slice($hash, 0, 5);
        $differentSuffix = '00000000000000000000000000000000000';

        $http = new HttpFactory();
        $http->fake(dict[
            'api.pwnedpasswords.com/*' =>
                HttpFactory::response($differentSuffix.':5', 200),
        ]);

        $verifier = new NotPwnedVerifier($http);

        self::assertTrue(
            $verifier->verify(shape('value' => $password, 'threshold' => 0)),
        );

        $http->assertSent(
            ($request, $_) ==> $request->url() ===
                'https://api.pwnedpasswords.com/range/'.$hashPrefix &&
                $request->hasHeader('Add-Padding'),
        );
    }

    public function testDnsDown(): void {
        $container = new Container();
        $container->instance<Handler>(new Handler());
        Container::setInstance($container);
        Facade::setFacadeApplication($container);
        $exceptionHandler = Exceptions::fake();

        $http = new HttpFactory();
        $http->fake(HttpFactory::failedConnection());

        $verifier = new NotPwnedVerifier($http);

        self::assertTrue(
            $verifier->verify(shape('value' => 123123123, 'threshold' => 0)),
        );

        $exceptionHandler->assertReported(nameof ConnectionException);
        Facade::clearResolvedInstances();
    }
}

<<__EntryPoint>>
async function laravel_validation_validation_not_pwned_verifier_test(
): Awaitable<void> {
    await (new ValidationNotPwnedVerifierTest())->run();
}
