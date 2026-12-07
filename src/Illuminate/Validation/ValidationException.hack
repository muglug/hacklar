namespace Illuminate\Validation;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Http\Response;

case type ValidationMessage = string | vec<string>;

final class ValidationException extends \RuntimeException {
    public int $status = 422;
    public ?string $redirectTo = null;

    public function __construct(
        public dict<string, vec<string>> $errors,
        public ?Response $response = null,
        public string $errorBag = 'default',
    ) {
        parent::__construct(self::summarize($errors));
    }

    // The first message, noting how many more follow.
    protected static function summarize(
        dict<string, vec<string>> $errors,
    ): string {
        $messages = Vec\flatten(vec($errors));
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

    public static function withMessages(
        dict<string, ValidationMessage> $messages,
    ): ValidationException {
        $errors = dict[];
        foreach ($messages as $field => $value) {
            $list = $value is string ? vec[$value] : Vec\unique($value);
            if (!C\is_empty($list)) $errors[$field] = $list;
        }
        return new ValidationException($errors);
    }

    public function errors(): dict<string, vec<string>> {
        return $this->errors;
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
