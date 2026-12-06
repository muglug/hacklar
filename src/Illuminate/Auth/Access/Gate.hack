namespace Illuminate\Auth\Access;

use type Hacklar\HttpError;

// The same typed policy can be used in route middleware, jobs, or services.
final class Gate<T> {
    public function __construct(
        private (function(string, T): AuthorizationDecision) $policy,
    ) {}

    public function allows(string $identity, T $resource): bool {
        return $this->inspect($identity, $resource)->allowed();
    }

    public function denies(string $identity, T $resource): bool {
        return $this->inspect($identity, $resource)->denied();
    }

    public function inspect(string $identity, T $resource): Response {
        return $this->toResponse($this->evaluate($identity, $resource));
    }

    public function authorize(string $identity, T $resource): Response {
        $decision = $this->evaluate($identity, $resource);
        if ($decision === false) throw new HttpError(403, 'Forbidden');
        return $this->toResponse($decision)->authorize();
    }

    public function raw(string $identity, T $resource): AuthorizationDecision {
        $policy = $this->policy;
        return $policy($identity, $resource);
    }

    private function evaluate(
        string $identity,
        T $resource,
    ): AuthorizationDecision {
        try {
            return $this->raw($identity, $resource);
        } catch (AuthorizationException $error) {
            return $error->toResponse();
        }
    }

    private function toResponse(AuthorizationDecision $decision): Response {
        if ($decision is Response) return $decision;
        return $decision ? Response::allow() : Response::deny('Forbidden');
    }
}
