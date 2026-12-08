namespace Hacklar\Test\Laravel\Integration\Bus;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Bus\Dispatcher;
use type Illuminate\Http\Response;

/**
 * Port of laravel/framework tests/Integration/Bus/DispatcherTest.php.
 *
 * dispatch(...)->afterResponse() is the bus dispatcher's
 * dispatchAfterResponse() of a closure command. Laravel expects the
 * exception to reach Log::error() through a mock; here a reportable
 * callback on the application's exception handler records it.
 */
final class DispatcherTest extends ApplicationTestCase {
    public async function test_dispatching_after_response_does_not_interrupt_response_output_even_with_exceptions(
    ): Awaitable<void> {
        $reported = new \HH\Lib\Ref(vec[]);
        $this->app->errors->reportable<\RuntimeException>(
            (\RuntimeException $e) ==> {
                $reported->value[] = $e->getMessage();
                return false;
            },
        );
        $this->app
            ->router()
            ->get('/test', async $_ ==> {
                await (new Dispatcher())->dispatchAfterResponse(
                    async () ==> {
                        throw new \RuntimeException('thrown after response');
                    },
                );
                return new Response('response before dispatch');
            });

        (await $this->get('/test'))
            ->assertSee('response before dispatch')
            ->assertStatus(200);

        self::assertSame(vec['thrown after response'], $reported->value);
    }
}

<<__EntryPoint>>
async function laravel_integration_bus_dispatcher_test(): Awaitable<void> {
    await (new DispatcherTest())->run();
}
