namespace Hacklar\Test\Laravel\Notifications;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Notifications\Messages\SimpleMessage as Message;

// Port of laravel/framework tests/Notifications/NotificationMessageTest.php.
// Nothing is left out.
final class NotificationMessageTest extends TestCase {
    public function testLevelCanBeRetrieved(): void {
        $message = new Message();
        self::assertSame('info', $message->level);

        $message = new Message();
        $message->level('error');
        self::assertSame('error', $message->level);
    }

    public function testMessageFormatsMultiLineText(): void {
        $message = new Message();
        $message->with('
            This is a
            single line of text.
        ');

        self::assertSame(
            'This is a single line of text.',
            $message->introLines[0],
        );

        $message = new Message();
        $message->with(vec[
            'This is a',
            'single line of text.',
        ]);

        self::assertSame(
            'This is a single line of text.',
            $message->introLines[0],
        );
    }
}

<<__EntryPoint>>
async function laravel_notifications_message_test(): Awaitable<void> {
    await (new NotificationMessageTest())->run();
}
