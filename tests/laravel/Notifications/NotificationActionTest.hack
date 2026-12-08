namespace Hacklar\Test\Laravel\Notifications;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Notifications\Action;

// Port of laravel/framework tests/Notifications/NotificationActionTest.php.
// Nothing is left out.
final class NotificationActionTest extends TestCase {
    public function testActionIsCreatedProperly(): void {
        $action = new Action('Text', 'url');

        self::assertSame('Text', $action->text);
        self::assertSame('url', $action->url);
    }
}

<<__EntryPoint>>
async function laravel_notifications_action_test(): Awaitable<void> {
    await (new NotificationActionTest())->run();
}
