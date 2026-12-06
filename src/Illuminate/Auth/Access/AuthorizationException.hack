namespace Illuminate\Auth\Access;

final class AuthorizationException extends \Exception {
    private ?Response $response = null;
    private ?int $status = null;
    private mixed $responseCode;

    public function __construct(
        ?string $message = null,
        mixed $code = null,
        ?\Exception $previous = null,
    ) {
        parent::__construct(
            $message ?? 'This action is unauthorized.',
            $code is int ? $code : 0,
            $previous,
        );
        $this->responseCode = \HH\legacy_is_truthy($code) ? $code : 0;
    }

    public function response(): ?Response {
        return $this->response;
    }

    public function setResponse(Response $response): this {
        $this->response = $response;
        return $this;
    }

    public function withStatus(?int $status): this {
        $this->status = $status;
        return $this;
    }

    public function asNotFound(): this {
        return $this->withStatus(404);
    }

    public function hasStatus(): bool {
        return $this->status is nonnull;
    }

    public function status(): ?int {
        return $this->status;
    }

    public function toResponse(): Response {
        return Response::deny($this->getMessage(), $this->responseCode)
            ->withStatus($this->status);
    }
}
