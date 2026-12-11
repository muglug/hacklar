namespace Hacklar\Test\Laravel\Broadcasting;

use type HackCompat\Broadcasting\Ably;
use type Illuminate\Broadcasting\Broadcasters\{
    Ably2Broadcaster,
    AblyBroadcaster,
};

/**
 * Port of laravel/framework tests/Broadcasting/Ably2BroadcasterTest.php,
 * which repeats AblyBroadcasterTest for Ably2Broadcaster: this class runs
 * AblyBroadcasterTest's cases (see its header for the Hack differences)
 * against Ably2Broadcaster. Nothing is left out: the inherited cases are
 * testAuthCallValidAuthenticationResponseWithPrivateChannelWhenCallbackReturnTrue,
 * testAuthThrowAccessDeniedHttpExceptionWithPrivateChannelWhenCallbackReturnFalse,
 * testAuthThrowAccessDeniedHttpExceptionWithPrivateChannelWhenRequestUserNotFound,
 * testAuthCallValidAuthenticationResponseWithPresenceChannelWhenCallbackReturnAnArray,
 * testAuthThrowAccessDeniedHttpExceptionWithPresenceChannelWhenCallbackReturnNull and
 * testAuthThrowAccessDeniedHttpExceptionWithPresenceChannelWhenRequestUserNotFound.
 */
final class Ably2BroadcasterTest extends AblyBroadcasterTest {
    <<__Override>>
    protected function makeBroadcaster(Ably $ably): AblyBroadcaster {
        return new Ably2Broadcaster($ably);
    }
}

<<__EntryPoint>>
async function laravel_broadcasting_ably2_broadcaster_test(): Awaitable<void> {
    await (new Ably2BroadcasterTest())->run();
}
