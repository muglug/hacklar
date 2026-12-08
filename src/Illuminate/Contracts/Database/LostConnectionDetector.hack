namespace Illuminate\Contracts\Database;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract; applications bind their own detectors. */
interface LostConnectionDetector {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function causedByLostConnection(\Throwable $e): bool;
}
