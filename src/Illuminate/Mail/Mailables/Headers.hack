namespace Illuminate\Mail\Mailables;

use namespace HH\Lib\{Dict, Str, Vec};

final class Headers {
    use \Illuminate\Support\Traits\Conditionable;

    // Create a new instance of headers for a message.
    public function __construct(
        public ?string $messageId = null,
        public vec<string> $references = vec[],
        public dict<string, string> $text = dict[],
    ) {}

    // Set the message ID.
    public function messageId(string $messageId): this {
        $this->messageId = $messageId;
        return $this;
    }

    // Set the message IDs referenced by this message.
    public function references(vec<string> $references): this {
        $this->references = Vec\concat($this->references, $references);
        return $this;
    }

    // Set the headers for this message.
    public function text(dict<string, string> $text): this {
        $this->text = Dict\merge($this->text, $text);
        return $this;
    }

    // Get the references header as a string.
    public function referencesString(): string {
        return Str\join(
            Vec\map(
                $this->references,
                $messageId ==> \Illuminate\Support\Str::finish(
                    \Illuminate\Support\Str::start($messageId, '<'),
                    '>',
                ),
            ),
            ' ',
        );
    }
}
