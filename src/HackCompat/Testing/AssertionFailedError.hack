namespace HackCompat\Testing;

// PHPUnit's AssertionFailedError: thrown by the assertions when they fail.
final class AssertionFailedError extends \Exception {
    // Adds context to the failure, as Laravel's TestResponseAssert does
    // through reflection on the message.
    public function appendMessage(string $message): void {
        $this->message .= $message;
    }
}
