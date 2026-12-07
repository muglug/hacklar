namespace Illuminate\Auth\Access;

// Response helpers for gates and policies.
trait HandlesAuthorization {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    protected function allow(
        ?string $message = null,
        mixed $code = null,
    ): Response {
        return Response::allow($message, $code);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function deny(
        ?string $message = null,
        mixed $code = null,
    ): Response {
        return Response::deny($message, $code);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function denyWithStatus(
        int $status,
        ?string $message = null,
        mixed $code = null,
    ): Response {
        return Response::denyWithStatus($status, $message, $code);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function denyAsNotFound(
        ?string $message = null,
        mixed $code = null,
    ): Response {
        return Response::denyWithStatus(404, $message, $code);
    }
}
