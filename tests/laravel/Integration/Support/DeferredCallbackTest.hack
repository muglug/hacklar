namespace Hacklar\Test\Laravel\Integration\Support;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Bus\Dispatcher;
use type Illuminate\Foundation\Http\Middleware\InvokeDeferredCallbacks;
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework tests/Integration/Support/DeferredCallbackTest.php.
 *
 * defer() pushes onto the request's deferred callbacks. The sync job is a
 * closure command run in process by a bus dispatcher; the application
 * binds no bus (Laravel's BusServiceProvider is not ported).
 */
final class DeferredCallbackTest extends ApplicationTestCase {
    public async function test_deferred_callback_is_not_discarded_by_sync_job(
    ): Awaitable<void> {
        $executed = new \HH\Lib\Ref(false);
        $this->app
            ->router()
            ->get('/test', async (Request $request) ==> {
                $request->deferred->push(async () ==> {
                    $executed->value = true;
                });
                await (new Dispatcher())->dispatchSync(async () ==> {});
                return new Response();
            })
            ->middleware(vec[new InvokeDeferredCallbacks()]);

        await $this->get('/test');

        self::assertTrue($executed->value);
    }

    public async function test_callbacks_deferred_within_a_deferred_callback_are_invoked(
    ): Awaitable<void> {
        $result = new \HH\Lib\Ref(vec[]);
        $this->app
            ->router()
            ->get('/test', async (Request $request) ==> {
                $request->deferred->push(async () ==> {
                    $result->value[] = 'first';
                    $request->deferred->push(async () ==> {
                        $result->value[] = 'second';
                    });
                });
                return new Response();
            });

        await $this->get('/test');

        self::assertSame(vec['first', 'second'], $result->value);
    }
}

<<__EntryPoint>>
async function laravel_integration_support_deferred_callback_test(
): Awaitable<void> {
    await (new DeferredCallbackTest())->run();
}
