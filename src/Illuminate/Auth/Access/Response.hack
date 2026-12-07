namespace Illuminate\Auth\Access;

use type Illuminate\Contracts\Support\Arrayable;

case type AuthorizationDecision = bool | Response;

<<__ConsistentConstruct>>
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel supplies subclass-aware authorization factories. */
class Response implements Arrayable<string, mixed>, \StringishObject {
    private ?int $status = null;

    public function __construct(
        private bool $allowed,
        private ?string $message = '',
        private mixed $code = null,
    ) {}

    <<__NeedsConcrete>>
    public static function allow(
        ?string $message = null,
        mixed $code = null,
    ): this {
        return new static(true, $message, $code);
    }

    <<__NeedsConcrete>>
    public static function deny(
        ?string $message = null,
        mixed $code = null,
    ): this {
        return new static(false, $message, $code);
    }

    <<__NeedsConcrete>>
    public static function denyWithStatus(
        int $status,
        ?string $message = null,
        mixed $code = null,
    ): this {
        return static::deny($message, $code)->withStatus($status);
    }

    <<__NeedsConcrete>>
    public static function denyAsNotFound(
        ?string $message = null,
        mixed $code = null,
    ): this {
        return static::denyWithStatus(404, $message, $code);
    }

    public function allowed(): bool {
        return $this->allowed;
    }

    public function denied(): bool {
        return !$this->allowed();
    }

    public function message(): ?string {
        return $this->message;
    }

    public function code(): mixed {
        return $this->code;
    }

    public function authorize(): this {
        if ($this->denied()) {
            throw (new AuthorizationException($this->message(), $this->code()))
                ->setResponse($this)
                ->withStatus($this->status);
        }
        return $this;
    }

    public function withStatus(?int $status): this {
        $this->status = $status;
        return $this;
    }

    public function asNotFound(): this {
        return $this->withStatus(404);
    }

    public function status(): ?int {
        return $this->status;
    }

    public function toArray(): dict<string, mixed> {
        return dict[
            'allowed' => $this->allowed(),
            'message' => $this->message(),
            'code' => $this->code(),
        ];
    }

    public function __toString(): string {
        return $this->message() ?? '';
    }
}
