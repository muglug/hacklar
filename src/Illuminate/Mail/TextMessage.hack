namespace Illuminate\Mail;

/**
 * Laravel's message wrapper handed to a mail's plain-text view as
 * $data['message']: embedding returns an empty string, since a text part
 * cannot show inline images. Laravel forwards every other call to the
 * wrapped message through __call; here message() returns it. Laravel
 * uses it for the text part of Markdown mail, which is not ported (there
 * is no Markdown parser), so nothing constructs it yet.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class TextMessage {
    // Create a new text message instance.
    public function __construct(protected Message $message) {}

    // Embed a file in the message and get the CID: nothing, in text.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API for text views. */
    public function embed(/* HAKANA_IGNORE[UnusedParameter] Laravel API. */ AttachmentFile $file): string {
        return '';
    }

    // Embed in-memory data in the message and get the CID: nothing, in text.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API for text views. */
    public function embedData(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $data,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        string $name,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $contentType = null,
    ): string {
        return '';
    }

    // Hack-only: the wrapped message, where Laravel forwards calls to it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API for text views. */
    private function message(): Message {
        return $this->message;
    }
}
