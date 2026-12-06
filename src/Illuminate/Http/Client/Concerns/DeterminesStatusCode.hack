namespace Illuminate\Http\Client\Concerns;

trait DeterminesStatusCode {
    abstract public function status(): int;
    abstract public function body(): string;

    public function ok(): bool {
        return $this->status() === 200;
    }
    public function created(): bool {
        return $this->status() === 201;
    }
    public function accepted(): bool {
        return $this->status() === 202;
    }

    public function noContent(int $status = 204): bool {
        return $this->status() === $status && $this->body() === '';
    }

    public function movedPermanently(): bool {
        return $this->status() === 301;
    }
    public function found(): bool {
        return $this->status() === 302;
    }
    public function notModified(): bool {
        return $this->status() === 304;
    }
    public function badRequest(): bool {
        return $this->status() === 400;
    }
    public function unauthorized(): bool {
        return $this->status() === 401;
    }
    public function paymentRequired(): bool {
        return $this->status() === 402;
    }
    public function forbidden(): bool {
        return $this->status() === 403;
    }
    public function notFound(): bool {
        return $this->status() === 404;
    }
    public function requestTimeout(): bool {
        return $this->status() === 408;
    }
    public function conflict(): bool {
        return $this->status() === 409;
    }
    public function unprocessableContent(): bool {
        return $this->status() === 422;
    }
    public function unprocessableEntity(): bool {
        return $this->unprocessableContent();
    }
    public function tooManyRequests(): bool {
        return $this->status() === 429;
    }
}
