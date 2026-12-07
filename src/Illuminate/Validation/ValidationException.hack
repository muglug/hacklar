namespace Illuminate\Validation;

use namespace HH\Lib\{C, Dict};
use type Illuminate\Http\Response;

case type ValidationMessage = string | vec<string>;

// Laravel's ValidationException wraps the validator that failed; its
// errors are the validator's messages. There is no translator, so the
// summary is in English.
final class ValidationException extends \RuntimeException {
    public int $status = 422;
    public ?string $redirectTo = null;

    public function __construct(
        public Validator $validator,
        public ?Response $response = null,
        public string $errorBag = 'default',
    ) {
        parent::__construct(self::summarize($validator));
    }

    public static function withMessages(
        dict<string, ValidationMessage> $messages,
    ): this {
        $validator = new Validator(dict[]);
        foreach ($messages as $key => $value) {
            foreach ($value is string ? vec[$value] : $value as $message)
                $validator->add($key, $message);
        }
        return new static($validator);
    }

    // The first message, noting how many more follow.
    protected static function summarize(Validator $validator): string {
        $messages = $validator->errors()->all();
        if (C\is_empty($messages)) return 'The given data was invalid.';
        $count = C\count($messages) - 1;
        return $count === 0
            ? $messages[0]
            : $messages[0].
            ' (and '.
            $count.
            ' more '.
            ($count === 1 ? 'error' : 'errors').
            ')';
    }

    // The validator's messages, keyed by attribute.
    public function errors(): dict<string, vec<string>> {
        return Dict\map_keys(
            $this->validator->errors()->messages(),
            $key ==> (string)$key,
        );
    }

    public function status(int $status): this {
        $this->status = $status;
        return $this;
    }

    public function errorBag(string $errorBag): this {
        $this->errorBag = $errorBag;
        return $this;
    }

    public function redirectTo(string $url): this {
        $this->redirectTo = $url;
        return $this;
    }

    public function getResponse(): ?Response {
        return $this->response;
    }
}
