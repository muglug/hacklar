namespace Illuminate\Auth\Access;

final class AuthorizationException extends \Exception {
  private ?int $status = null;

  public function __construct(?string $message = null, int $code = 0) {
    parent::__construct($message ?? 'This action is unauthorized.', $code);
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
}
